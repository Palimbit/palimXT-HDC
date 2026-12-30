// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
//
// XT fixed disk adapter: ports 320h-323h, DMA channel 3, IRQ 5, six-byte
// device control block (DCB), one completion byte, four sense bytes, one
// 516-byte sector buffer, image-backed drive 0. Drive 1 is never ready.
//
// Section numbers in the comments refer to docs/cleanroom-spec.md.
//
//   port  read                                  write
//   320h  data, sense bytes, completion byte    DCB, parameter and data bytes
//   321h  hardware status                       controller reset
//   322h  configuration switches                controller select
//   323h  FFh                                   DMA/IRQ mask (bit 0 DRQ, bit 1 IRQ)
//
// Hardware status: bit 5 IRQ, 4 DRQ, 3 BUSY, 2 C/D, 1 I/O, 0 REQ.
//
// Media back end: one byte per request; media_lba is
// (cylinder * heads + head) * 17 + sector and media_offset 0-511 the byte
// inside it. A sector is written in offset order 0..511. A response with
// media_error != 0 marks a failed byte.
module palim_xt_fixed_disk #(
 // Controller overhead per command in TIMING_MODE 1 (undocumented, Q12).
 parameter integer COMMAND_CLOCKS=12000,
 // Back-end response limit; on expiry media_fault is set.
 parameter integer MEDIA_TIMEOUT_CLOCKS=262144,
 parameter integer CLOCK_HZ=48000000,
 // 0: instantaneous: seek, rotation and command overhead take no time.
 // 1: period: 3600 rpm, 17 sectors per track, step rate from the control
 //    byte, 15 ms head settling, interleave from the last format command.
 parameter integer TIMING_MODE=1,
 // REQ, DRQ and IRQ stay low this long after the sixth DCB byte (2.1).
 parameter integer REQ_QUIET_CLOCKS=4800,
 // Bit 2 of the status in the data phases; the status phase reads the
 // inverse and the command phase always reads 1 (1.3, Q1).
 parameter bit CD_DATA_BIT=1'b0,
 // Interleave assumed for tracks not formatted since reset (Q13).
 parameter integer DEFAULT_INTERLEAVE=3,
 // Data field written by the format commands: 0 FORMAT_FILL, 1 the sector
 // buffer (Q8).
 parameter bit FORMAT_FROM_BUFFER=1'b0,
 parameter logic [7:0] FORMAT_FILL=8'h6c
)(
 input wire clk,reset,
 input wire io_valid,output wire io_ready,input wire io_write,input wire [1:0] io_address,input wire [7:0] io_wdata,
 output reg io_rsp_valid,input wire io_rsp_ready,output reg [7:0] io_rdata,
 input wire dma_valid,output wire dma_ready,input wire dma_write,input wire [7:0] dma_wdata,
 output reg dma_rsp_valid,input wire dma_rsp_ready,output reg [7:0] dma_rdata,
 input wire dma_tc,input wire dma_eop_n,output wire drq3,output wire irq5,
 input wire media_present,write_protected,input wire [31:0] media_sectors,input wire [1:0] drive_type,
 output wire media_valid,input wire media_ready,output wire media_write,output wire [31:0] media_lba,
 output wire [8:0] media_offset,output wire [7:0] media_wdata,
 input wire media_rsp_valid,output wire media_rsp_ready,input wire [7:0] media_rdata,input wire [2:0] media_error,
 output reg media_fault,output wire [7:0] status_probe,output wire [7:0] command_probe,
 output reg seek_event,
 // 1 removes the mechanical delays at run time, as TIMING_MODE 0: seeks,
 // head settling, rotational latency, sector times and the command overhead
 // take no time. Results, sense bytes, status phases, IRQ and DMA requests
 // are the same. The REQ quiet time and the back-end limit are kept. With
 // TIMING_MODE 0 it has no effect.
 input wire fast
);
 // ---------------------------------------------------------------- timing
 localparam integer REV_CLKS=CLOCK_HZ/60;              // 3600 rpm
 localparam integer SECTOR_CLKS=REV_CLKS/17;           // 17 sectors per track
 localparam integer STEP_3MS=CLOCK_HZ/1000*3;
 localparam integer STEP_200US=CLOCK_HZ/5000;
 localparam integer STEP_70US=CLOCK_HZ/100000*7;
 localparam integer SETTLE_CLKS=CLOCK_HZ/1000*15;
 localparam integer DW=$clog2(SETTLE_CLKS+STEP_3MS+SECTOR_CLKS+COMMAND_CLOCKS+1);
 localparam integer TW=$clog2(MEDIA_TIMEOUT_CLOCKS+1);
 localparam integer QW=REQ_QUIET_CLOCKS>0 ? $clog2(REQ_QUIET_CLOCKS+1):1;
 localparam integer SW=$clog2(SECTOR_CLKS+1);
 localparam bit PERIOD=TIMING_MODE!=0;
 wire period=PERIOD && !fast;
 wire [DW-1:0] sector_delay=period ? SECTOR_CLKS[DW-1:0]:{DW{1'b0}};
 wire [DW-1:0] command_delay=period ? COMMAND_CLOCKS[DW-1:0]:{DW{1'b0}};

 // ---------------------------------------------------------------- states
 localparam logic [4:0]
  S_IDLE=5'd0,S_CMD=5'd1,S_DECODE=5'd2,S_OVERHEAD=5'd3,S_PARAM=5'd4,S_SENSE=5'd5,S_HOST_IN=5'd6,S_HOST_OUT=5'd7,
  S_CHECK=5'd8,S_SEEK0=5'd9,S_SEEK=5'd10,S_ROT=5'd11,S_FILL=5'd12,S_ECC=5'd13,S_FLUSH=5'd14,S_SECT_END=5'd15,
  S_STATUS=5'd16,S_CHECK2=5'd17;

 reg [4:0] st,st_d;
 reg [1:0] mask;
 reg [2:0] dcb_count;
 reg [7:0] opcode;
 reg drive;
 reg [4:0] head;
 reg [5:0] sector;
 reg [9:0] cylinder;
 reg [7:0] count_byte;           // DCB byte 4: block count or interleave
 reg [8:0] blocks;               // 1-256; a count of 0 means 256 (Q6)
 reg [2:0] step_code;            // DCB byte 5 bits 2-0
 reg [5:0] error_code;           // sense type and code of the running command
 reg [9:0] ptr,ptr_d;            // buffer pointer, also the media offset
 reg we,we_d;reg [7:0] wd;reg [9:0] wa;  // buffer write port
 reg [DW-1:0] delay;
 reg [QW-1:0] quiet;
 reg [9:0] steps;reg settle_pending;
 reg [9:0] current_cylinder;
 reg [4:0] rot_slot;reg [SW-1:0] rot_phase;   // angular position: slot 0-16, clocks into it
 reg [4:0] slot_target;reg [5:0] slot_steps;
 reg [4:0] interleave,format_interleave;
 reg [31:0] ecc;
 reg [19:0] lba;
 // Initialize Drive Characteristics, one set per drive (2.8, Q14).
 reg [10:0] p_cylinders0,p_cylinders1;
 reg [4:0] p_heads0,p_heads1;
 // Sense data (2.6).
 reg [5:0] sense_code;reg sense_valid,sense_drive;reg [4:0] sense_head;reg [9:0] sense_cylinder;reg [5:0] sense_sector;
 // Back end: one request in flight. A request whose command was aborted or
 // timed out stays in flight, marked stale, and no other is sent until its
 // response has been absorbed.
 reg media_wait,media_stale;reg [TW-1:0] media_timer;

 // ---------------------------------------------------------------- command decode (2.5)
 wire op_test=opcode==8'h00,op_recal=opcode==8'h01,op_sense=opcode==8'h03,op_fmt_drive=opcode==8'h04,
      op_verify=opcode==8'h05,op_fmt_track=opcode==8'h06,op_fmt_bad=opcode==8'h07,op_read=opcode==8'h08,
      op_write=opcode==8'h0a,op_seek=opcode==8'h0b,op_init=opcode==8'h0c,op_burst=opcode==8'h0d,
      op_rdbuf=opcode==8'h0e,op_wrbuf=opcode==8'h0f,op_ramdiag=opcode==8'he0,op_drvdiag=opcode==8'he3,
      op_ctldiag=opcode==8'he4,op_rdlong=opcode==8'he5,op_wrlong=opcode==8'he6;
 wire op_format=op_fmt_drive || op_fmt_track || op_fmt_bad;
 wire op_reads=op_read || op_rdlong || op_verify;
 wire op_writes=op_write || op_wrlong;
 wire op_long=op_rdlong || op_wrlong;
 wire op_valid=op_test || op_recal || op_sense || op_format || op_reads || op_writes || op_seek ||
               op_init || op_burst || op_rdbuf || op_wrbuf || op_ramdiag || op_drvdiag || op_ctldiag;
 // Commands that address the drive; their sense address is valid.
 wire op_drive=op_test || op_recal || op_format || op_reads || op_writes || op_seek || op_drvdiag;
 wire drive_ready=!drive && media_present;
 wire [9:0] last_byte=op_long ? 10'd515:10'd511;

 // ---------------------------------------------------------------- address arithmetic
 wire [10:0] cyl_limit=drive ? p_cylinders1:p_cylinders0;
 wire [4:0] head_limit=drive ? p_heads1:p_heads0;
 wire [14:0] track_index={5'd0,cylinder}*{10'd0,head_limit}+{10'd0,head};
 wire [19:0] lba_next={1'b0,track_index,4'd0}+{5'd0,track_index}+{14'd0,sector};
 wire cylinder_illegal={1'b0,cylinder}>=cyl_limit || head>=head_limit;
 wire address_illegal=cylinder_illegal || sector>=6'd17;
 wire last_sector=sector==6'd16;
 wire roll_head=last_sector || op_drvdiag;       // the diagnostic visits one ID per track
 wire [4:0] head_plus=head+5'd1;
 wire roll_cylinder=roll_head && head_plus>=head_limit;
 wire [10:0] cylinder_plus={1'b0,cylinder}+11'd1;
 wire walk_done=roll_cylinder && cylinder_plus>=cyl_limit;
 // Physical slot of logical sector s at interleave n is (s * n) mod 17,
 // accumulated one addition per clock while waiting for the slot.
 wire [5:0] slot_sum={1'b0,slot_target}+{1'b0,interleave};

 // ---------------------------------------------------------------- sector buffer (one block RAM)
 reg [7:0] buffer[0:1023];
 reg [7:0] q;
 always @(posedge clk)begin
  if(we)buffer[wa]<=wd;
  q<=buffer[ptr];
 end
 wire q_ok=ptr==ptr_d && !we_d;

 // ---------------------------------------------------------------- host visible status (1.3)
 wire quiet_hold=quiet!=0;
 wire host_in=st==S_HOST_IN,host_out=st==S_HOST_OUT;
 wire byte_ready=(host_in && q_ok) || host_out;
 assign drq3=mask[0] && !quiet_hold && byte_ready && !dma_rsp_valid;
 assign irq5=mask[1] && !quiet_hold && st==S_STATUS;
 reg [3:0] phase_bits;           // BUSY, C/D, I/O, REQ
 always @*begin
  case(st)
   S_IDLE:phase_bits=4'b0000;
   S_CMD:phase_bits={3'b110,dcb_count!=3'd6};
   S_PARAM,S_HOST_OUT:phase_bits={1'b1,CD_DATA_BIT,2'b01};
   S_SENSE:phase_bits={1'b1,CD_DATA_BIT,2'b11};
   S_HOST_IN:phase_bits={1'b1,CD_DATA_BIT,1'b1,q_ok};
   S_STATUS:phase_bits={1'b1,!CD_DATA_BIT,2'b11};
   default:phase_bits=4'b1100;   // busy, executing
  endcase
  if(quiet_hold && st!=S_IDLE && st!=S_CMD)phase_bits=4'b1100;
 end
 wire [7:0] status={2'b00,irq5,drq3,phase_bits};
 // Bits 3-2 drive 0 table index, bits 1-0 drive 1 (1.6); upper nibble Q4.
 wire [7:0] switches={4'hf,drive_type,2'b11};
 wire [7:0] completion={2'b00,drive,3'b000,error_code!=0,1'b0};
 reg [7:0] sense_byte;
 always @*begin
  case(ptr[1:0])
   2'd0:sense_byte={sense_valid,1'b0,sense_code};
   2'd1:sense_byte={2'b00,sense_drive,sense_head};
   2'd2:sense_byte={sense_cylinder[9:8],sense_sector};
   default:sense_byte=sense_cylinder[7:0];
  endcase
  if(op_burst)sense_byte=8'h00;   // no correctable error is ever reported
 end
 assign status_probe=status;
 assign command_probe=opcode;

 // ---------------------------------------------------------------- handshakes
 assign io_ready=!io_rsp_valid && q_ok;
 wire io_take=io_valid && io_ready;
 assign dma_ready=!dma_rsp_valid && q_ok && !io_take;
 wire dma_take=dma_valid && dma_ready;
 wire io_data_read=io_take && !io_write && io_address==2'd0;
 wire io_data_write=io_take && io_write && io_address==2'd0;
 wire port_reset=io_take && io_write && io_address==2'd1;
 wire host_read_byte=host_in && ((io_data_read && !quiet_hold) || (dma_take && !dma_write && drq3));
 wire host_write_byte=host_out && ((io_data_write && !quiet_hold) || (dma_take && dma_write && drq3));
 wire [7:0] host_wdata=io_data_write ? io_wdata:dma_wdata;

 wire media_phase=st==S_FILL || st==S_FLUSH;
 assign media_valid=media_phase && !media_wait && (st==S_FILL || q_ok) && !media_rsp_valid;
 assign media_write=st==S_FLUSH;
 assign media_lba={12'd0,lba};
 assign media_offset=ptr[8:0];
 assign media_wdata=op_format && !FORMAT_FROM_BUFFER ? FORMAT_FILL:q;
 assign media_rsp_ready=1'b1;
 wire media_take=media_valid && media_ready;
 wire media_reply=media_rsp_valid && media_wait && !media_stale;
 // The limit is counted afresh for each command that has to wait behind a
 // stale request.
 wire media_enter=media_phase && st!=st_d;
 wire media_expired=(media_wait || media_valid) && !media_enter && media_timer==MEDIA_TIMEOUT_CLOCKS[TW-1:0];
 wire media_open=(media_wait && !media_rsp_valid) || media_take;

 // Step pulse period from the control byte (2.4).
 wire [DW-1:0] step_clks=step_code==3'd4 ? STEP_200US[DW-1:0]:step_code==3'd5 ? STEP_70US[DW-1:0]:STEP_3MS[DW-1:0];
 wire [4:0] after_seek=op_reads || op_writes || op_format ? S_ROT:op_drvdiag ? S_SECT_END:S_STATUS;

 // ---------------------------------------------------------------- main sequencer
 always @(posedge clk)begin
  we<=0;seek_event<=0;
  ptr_d<=ptr;we_d<=we;st_d<=st;
  if(delay!=0)delay<=delay-1'b1;
  if(quiet_hold)quiet<=quiet-1'b1;
  if(rot_phase==SECTOR_CLKS[SW-1:0]-1'b1)begin
   rot_phase<=0;rot_slot<=rot_slot==5'd16 ? 5'd0:rot_slot+1'b1;
  end else rot_phase<=rot_phase+1'b1;
  if(io_rsp_valid && io_rsp_ready)io_rsp_valid<=0;
  if(dma_rsp_valid && dma_rsp_ready)dma_rsp_valid<=0;

  if(media_take)media_wait<=1;
  if(media_rsp_valid && media_wait)begin media_wait<=0;media_stale<=0;end
  if(media_expired)begin media_fault<=1;if(media_open)media_stale<=1;media_timer<=0;end
  else if(media_take || media_rsp_valid || media_enter)media_timer<=0;
  else if(media_wait || media_valid)media_timer<=media_timer+1'b1;
  else media_timer<=0;

  // ------------------------------------------------------------ host ports
  if(io_take)begin
   io_rsp_valid<=1;io_rdata<=8'hff;
   if(!io_write)case(io_address)
    2'd0:begin
     if(st==S_STATUS)begin io_rdata<=completion;st<=S_IDLE;end
     else if(host_in)io_rdata<=q;
     else if(st==S_SENSE)begin
      io_rdata<=sense_byte;ptr<=ptr+1'b1;
      if(ptr==(op_burst ? 10'd0:10'd3))st<=S_STATUS;
     end
    end
    2'd1:io_rdata<=status;
    2'd2:io_rdata<=switches;
    default:io_rdata<=8'hff;
   endcase
   else case(io_address)
    2'd0:begin
     if(st==S_CMD && dcb_count!=3'd6)begin
      // DCB bytes are latched on every write, without waiting for REQ.
      dcb_count<=dcb_count+1'b1;
      case(dcb_count)
       3'd0:opcode<=io_wdata;
       3'd1:begin drive<=io_wdata[5];head<=io_wdata[4:0];end
       3'd2:begin cylinder[9:8]<=io_wdata[7:6];sector<=io_wdata[5:0];end
       3'd3:cylinder[7:0]<=io_wdata;
       3'd4:count_byte<=io_wdata;
       default:begin step_code<=io_wdata[2:0];quiet<=REQ_QUIET_CLOCKS[QW-1:0];st<=S_DECODE;end
      endcase
     end else if(st==S_PARAM)begin
      ptr<=ptr+1'b1;
      case(ptr[2:0])
       3'd0:if(drive)p_cylinders1[10:8]<=io_wdata[2:0];else p_cylinders0[10:8]<=io_wdata[2:0];
       3'd1:if(drive)p_cylinders1[7:0]<=io_wdata;else p_cylinders0[7:0]<=io_wdata;
       3'd2:if(drive)p_heads1<=io_wdata[4:0];else p_heads0<=io_wdata[4:0];
       default:begin end        // write current, precompensation, ECC burst: no effect on an image
      endcase
      if(ptr[2:0]==3'd7)st<=S_STATUS;
     end
    end
    2'd2:if(st==S_IDLE)begin st<=S_CMD;dcb_count<=0;end
    2'd3:mask<=io_wdata[1:0];
    default:begin end            // 321h: reset, below
   endcase
  end
  if(dma_take)begin
   dma_rsp_valid<=1;dma_rdata<=host_in ? q:8'hff;
  end

  // ------------------------------------------------------------ data phases
  if(host_read_byte)begin
   ptr<=ptr+1'b1;
   if(ptr==last_byte)st<=op_rdbuf ? S_STATUS:S_SECT_END;
  end
  if(host_write_byte)begin
   we<=1;wa<=ptr;wd<=host_wdata;ptr<=ptr+1'b1;
   if(ptr==last_byte)st<=op_wrbuf ? S_STATUS:S_SEEK0;
  end

  // ------------------------------------------------------------ execution
  case(st)
   S_DECODE:begin
    blocks<=count_byte==0 ? 9'd256:{1'b0,count_byte};
    error_code<=0;ptr<=0;delay<=command_delay;
    if(op_format)begin
     sector<=0;
     format_interleave<=count_byte==0 || count_byte>8'd16 ? 5'd1:count_byte[4:0];
    end
    if(op_drvdiag || op_recal)begin cylinder<=0;head<=0;sector<=0;end
    st<=S_OVERHEAD;
   end
   S_OVERHEAD:if(delay==0)begin
    if(!op_valid)begin error_code<=6'h20;st<=S_STATUS;end
    else if(op_drive && !drive_ready)begin error_code<=6'h04;st<=S_STATUS;end
    else if(op_init)st<=S_PARAM;
    else if(op_sense || op_burst)st<=S_SENSE;
    else if(op_rdbuf)st<=S_HOST_IN;
    else if(op_wrbuf)st<=S_HOST_OUT;
    else if(op_recal || op_drvdiag)st<=S_SEEK0;
    else if(op_seek)begin
     if(cylinder_illegal)begin error_code<=6'h21;st<=S_STATUS;end
     else st<=S_SEEK0;
    end
    else if(op_reads || op_writes || op_format)st<=S_CHECK;
    else st<=S_STATUS;          // test drive ready, RAM and controller diagnostics
   end
   S_CHECK:begin
    lba<=lba_next;ptr<=0;ecc<=0;slot_target<=0;slot_steps<=sector;
    if(address_illegal)begin error_code<=6'h21;st<=S_STATUS;end
    else st<=S_CHECK2;
   end
   S_CHECK2:begin
    if({12'd0,lba}>=media_sectors)begin error_code<=6'h14;st<=S_STATUS;end
    else if((op_writes || op_format) && write_protected)begin error_code<=6'h03;st<=S_STATUS;end
    else if(op_writes)st<=S_HOST_OUT;
    else st<=S_SEEK0;
   end
   S_SEEK0:begin
    ptr<=0;delay<=op_drvdiag ? sector_delay:{DW{1'b0}};
    if(cylinder!=current_cylinder)begin
     seek_event<=1;current_cylinder<=cylinder;
     steps<=cylinder>current_cylinder ? cylinder-current_cylinder:current_cylinder-cylinder;
     settle_pending<=1;
     if(period)begin delay<=0;st<=S_SEEK;end
     else st<=after_seek;
    end else st<=after_seek;
   end
   S_SEEK:if(delay==0)begin
    // Step pulses, then head settling (3.3).
    if(steps!=0)begin steps<=steps-1'b1;delay<=step_clks;end
    else if(settle_pending)begin settle_pending<=0;delay<=SETTLE_CLKS[DW-1:0];end
    else begin st<=after_seek;delay<=op_drvdiag ? sector_delay:{DW{1'b0}};end
   end
   S_ROT:begin
    // Wait for the sector's slot; a format starts at the index.
    if(period && slot_steps!=0)begin
     slot_steps<=slot_steps-1'b1;slot_target<=slot_sum>=6'd17 ? slot_sum[4:0]-5'd17:slot_sum[4:0];
    end
    else if(!period || (op_format && sector!=0) || (rot_phase==0 && rot_slot==(op_format ? 5'd0:slot_target)))begin
     delay<=sector_delay;
     st<=op_reads ? S_FILL:S_FLUSH;
    end
   end
   S_FILL:if(media_reply)begin
    if(media_error!=0)begin error_code<=6'h11;st<=S_STATUS;end
    else begin
     if(!op_verify)begin we<=1;wa<=ptr;wd<=media_rdata;end
     ecc[ptr[1:0]*8+:8]<=ecc[ptr[1:0]*8+:8]^media_rdata;
     ptr<=ptr+1'b1;
     if(ptr==10'd511)begin
      ptr<=op_rdlong ? 10'd512:10'd0;
      st<=op_rdlong ? S_ECC:op_verify ? S_SECT_END:S_HOST_IN;
     end
    end
   end
   S_ECC:begin
    // Four check bytes after the data: XOR of the bytes at offsets
    // i mod 4 (deterministic stand-in for the undocumented code, Q9).
    we<=1;wa<=ptr;wd<=ecc[ptr[1:0]*8+:8];ptr<=ptr+1'b1;
    if(ptr==10'd515)begin ptr<=0;st<=S_HOST_IN;end
   end
   S_FLUSH:if(media_reply)begin
    if(media_error!=0)begin error_code<=6'h03;st<=S_STATUS;end
    else begin
     ptr<=ptr+1'b1;
     if(ptr==10'd511)st<=S_SECT_END;
    end
   end
   S_SECT_END:if(delay==0)begin
    // Advance sector, then head, then cylinder (2.3).
    sector<=roll_head ? 6'd0:sector+1'b1;
    if(roll_head)head<=roll_cylinder ? 5'd0:head_plus;
    if(roll_cylinder)cylinder<=cylinder_plus[9:0];
    ptr<=0;
    if(op_format && last_sector && (!op_fmt_drive || walk_done))begin
     interleave<=format_interleave;st<=S_STATUS;
    end
    else if(op_format)st<=S_CHECK;
    else if(op_drvdiag)st<=walk_done ? S_STATUS:S_SEEK0;
    else begin
     blocks<=blocks-1'b1;
     st<=blocks==9'd1 ? S_STATUS:S_CHECK;
    end
   end
   default:begin end
  endcase

  if(media_expired && media_phase)begin error_code<=6'h04;st<=S_STATUS;end

  // ------------------------------------------------------------ controller reset (1.5, 7)
  if(port_reset)begin
   st<=S_IDLE;mask<=0;dcb_count<=0;quiet<=0;error_code<=0;
   if(media_open)media_stale<=1;
  end
  // Sense data: latched when a command reaches its status phase; Request
  // Sense reports it once.
  if(st==S_STATUS && st_d!=S_STATUS && !port_reset)begin
   if(op_sense)begin sense_code<=0;sense_valid<=0;end
   else begin
    sense_code<=error_code;sense_valid<=op_drive && op_valid;sense_drive<=drive;
    sense_head<=head;sense_cylinder<=cylinder;sense_sector<=sector;
   end
  end
  if(port_reset)begin sense_code<=0;sense_valid<=0;end

  if(reset)begin
   st<=S_IDLE;st_d<=S_IDLE;mask<=0;dcb_count<=0;opcode<=0;drive<=0;head<=0;sector<=0;cylinder<=0;count_byte<=0;
   blocks<=0;step_code<=0;error_code<=0;ptr<=0;ptr_d<=0;we<=0;we_d<=0;wd<=0;wa<=0;delay<=0;quiet<=0;steps<=0;
   settle_pending<=0;current_cylinder<=0;rot_slot<=0;rot_phase<=0;slot_target<=0;slot_steps<=0;interleave<=DEFAULT_INTERLEAVE[4:0];format_interleave<=5'd1;
   ecc<=0;lba<=0;
   // Power-up drive parameters (S1410 4.5.15): 153 cylinders, 4 heads.
   p_cylinders0<=11'd153;p_cylinders1<=11'd153;p_heads0<=5'd4;p_heads1<=5'd4;
   sense_code<=0;sense_valid<=0;sense_drive<=0;sense_head<=0;sense_cylinder<=0;sense_sector<=0;
   media_wait<=0;media_stale<=0;media_timer<=0;media_fault<=0;
   io_rsp_valid<=0;io_rdata<=0;dma_rsp_valid<=0;dma_rdata<=0;seek_event<=0;
  end
 end

 // DMA terminal count and EOP are not used: the controller counts the bytes
 // of each block itself (7, rule 8).
 /* verilator lint_off UNUSEDSIGNAL */
 wire unused_inputs=&{1'b0,dma_tc,dma_eop_n,op_fmt_track,op_fmt_bad,op_test,op_ramdiag,op_ctldiag,op_write,op_read};
 /* verilator lint_on UNUSEDSIGNAL */
endmodule
