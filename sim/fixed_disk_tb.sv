// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
//
// Self-checking bench for palim_xt_fixed_disk, written from
// docs/cleanroom-spec.md. The host side plays the role of the BIOS
// sequences of section 2.1; a single-transfer DMA engine and a byte-wide
// image back end complete the system.
//
// Macros: PERIOD=1 selects timing mode 1 (with a slow clock so a revolution
// is short); CD1=1 flips the C/D polarity parameter; FAST=1 holds the fast
// input at 1 for the whole bench (with PERIOD it must behave as mode 0).
`timescale 1ns/1ps
module fixed_disk_tb;
`ifdef PERIOD
 localparam integer TIMING=1;localparam integer HZ=6000000;   // revolution 100000 clocks
`else
 localparam integer TIMING=0;localparam integer HZ=48000000;
`endif
`ifdef CD1
 localparam bit CD=1'b1;
`else
 localparam bit CD=1'b0;
`endif
 localparam integer QUIET=200;
 localparam integer SECTORS=4096;        // image size used by the bench
 localparam integer TIMEOUT=3000;
 localparam [7:0] ST_CMD=8'h0d,ST_OUT=CD ? 8'h0d:8'h09,ST_IN=CD ? 8'h0f:8'h0b,ST_STAT=CD ? 8'h0b:8'h0f,ST_EXEC=8'h0c;

 reg clk=0;always #5 clk=~clk;
 reg reset=1;
 reg io_valid=0,io_write=0;reg [1:0] io_address=0;reg [7:0] io_wdata=0;wire io_ready,io_rsp_valid;wire [7:0] io_rdata;
 reg dma_valid=0,dma_write=0;reg [7:0] dma_wdata=0;wire dma_ready,dma_rsp_valid;wire [7:0] dma_rdata;
 wire drq3,irq5;
 reg media_present=1,write_protected=0;reg [31:0] media_sectors=SECTORS;reg [1:0] drive_type=2'd0;
 wire media_valid,media_write,media_fault,seek_event;wire [31:0] media_lba;wire [8:0] media_offset;wire [7:0] media_wdata;
 reg media_ready=0,media_rsp_valid=0;reg [7:0] media_rdata=0;reg [2:0] media_error=0;wire media_rsp_ready;
 wire [7:0] status_probe,command_probe;
`ifdef FAST
 reg fast=1;
`else
 reg fast=0;
`endif

 palim_xt_fixed_disk #(.COMMAND_CLOCKS(300),.MEDIA_TIMEOUT_CLOCKS(TIMEOUT),.CLOCK_HZ(HZ),.TIMING_MODE(TIMING),
  .REQ_QUIET_CLOCKS(QUIET),.CD_DATA_BIT(CD)) dut(
  .clk(clk),.reset(reset),
  .io_valid(io_valid),.io_ready(io_ready),.io_write(io_write),.io_address(io_address),.io_wdata(io_wdata),
  .io_rsp_valid(io_rsp_valid),.io_rsp_ready(1'b1),.io_rdata(io_rdata),
  .dma_valid(dma_valid),.dma_ready(dma_ready),.dma_write(dma_write),.dma_wdata(dma_wdata),
  .dma_rsp_valid(dma_rsp_valid),.dma_rsp_ready(1'b1),.dma_rdata(dma_rdata),
  .dma_tc(1'b0),.dma_eop_n(1'b1),.drq3(drq3),.irq5(irq5),
  .media_present(media_present),.write_protected(write_protected),.media_sectors(media_sectors),.drive_type(drive_type),
  .media_valid(media_valid),.media_ready(media_ready),.media_write(media_write),.media_lba(media_lba),
  .media_offset(media_offset),.media_wdata(media_wdata),.media_rsp_valid(media_rsp_valid),.media_rsp_ready(media_rsp_ready),
  .media_rdata(media_rdata),.media_error(media_error),.media_fault(media_fault),.status_probe(status_probe),
  .command_probe(command_probe),.seek_event(seek_event),.fast(fast));

 integer errors=0,checks=0;
 task automatic check(input bit ok,input [8*64-1:0] what);
  begin checks=checks+1;if(!ok)begin errors=errors+1;$display("FAIL %0s at %0t",what,$time);end end
 endtask

 // ------------------------------------------------------------ image back end
 reg [7:0] image[0:SECTORS*512-1];
 integer media_reads=0,media_writes=0,media_latency=2,error_lba=-1,hang=0,last_write_offset=511,order_errors=0;
 integer seeks=0;
 always @(posedge clk)if(seek_event)seeks=seeks+1;
 reg [31:0] r_lba;reg [8:0] r_off;reg r_write;reg [7:0] r_data;integer wait_left=0;reg busy=0;
 reg late_arm=0;reg [7:0] late_data=0;reg [2:0] late_error=0;integer late_clocks=0,late_after=0,late_sent=0,late_limit=1500;
 always @(posedge clk)begin
  media_rsp_valid<=0;media_ready<=!busy && !reset;
  if(media_valid && media_ready && !busy)begin
   busy<=1;media_ready<=0;r_lba<=media_lba;r_off<=media_offset;r_write<=media_write;r_data<=media_wdata;wait_left<=media_latency;
   if(media_write)begin
    // A sector is written in offset order and ends at 511.
    if(media_offset!=(last_write_offset+1)%512)order_errors=order_errors+1;
    last_write_offset=media_offset;
   end
  end else if(busy && hang==0)begin
   if(wait_left>0)wait_left<=wait_left-1;
   else begin
    busy<=0;media_rsp_valid<=1;media_error<=(r_lba==error_lba) ? 3'd1:3'd0;
    if(r_write)begin media_writes=media_writes+1;if(r_lba<SECTORS)image[r_lba*512+r_off]<=r_data;media_rdata<=0;end
    else begin media_reads=media_reads+1;media_rdata<=r_lba<SECTORS ? image[r_lba*512+r_off]:8'h00;end
   end
  end
  // A response that comes late, while the back end is free to accept another
  // request: five clocks after the next request, or late_limit clocks
  // after late_arm if no request comes.
  if(late_arm)begin
   late_clocks<=late_clocks+1;
   if(media_valid && media_ready)late_after<=1;else if(late_after!=0)late_after<=late_after+1;
   if(late_after==5 || (late_after==0 && late_clocks==late_limit))begin
    late_arm<=0;media_rsp_valid<=1;media_rdata<=late_data;media_error<=late_error;late_sent<=late_sent+1;
   end
  end else begin late_clocks<=0;late_after<=0;end
 end
 // Let a hung request go unanswered for now; its response follows later.
 task automatic answer_late(input [7:0] d,input [2:0] e);
  begin @(negedge clk);hang=0;busy=0;late_data=d;late_error=e;late_clocks=0;late_after=0;late_arm=1;end
 endtask

 // ------------------------------------------------------------ host memory and DMA engine (single transfers)
 reg [7:0] mem[0:262143];
 integer dma_ptr=0,dma_count=0,dma_done=0;reg dma_run=0,dma_to_device=0;reg dma_wait=0;integer dma_gap=0;
 always @(posedge clk)begin
  if(dma_valid && dma_ready)begin dma_valid<=0;dma_wait<=1;end
  else if(dma_wait && dma_rsp_valid)begin
   dma_wait<=0;if(!dma_to_device)mem[dma_ptr]<=dma_rdata;dma_ptr<=dma_ptr+1;dma_done<=dma_done+1;dma_gap<=3;
  end else if(dma_gap>0)dma_gap<=dma_gap-1;
  else if(dma_run && drq3 && !dma_valid && !dma_wait && dma_done<dma_count)begin
   dma_valid<=1;dma_write<=dma_to_device;dma_wdata<=mem[dma_ptr];
  end
 end
 task automatic dma_start(input integer base,input integer count,input bit to_device);
  begin dma_ptr=base;dma_count=count;dma_done=0;dma_to_device=to_device;dma_run=1;end
 endtask

 // ------------------------------------------------------------ port access
 task automatic io(input bit wr,input [1:0] a,input [7:0] d,output [7:0] r);
  begin
   @(negedge clk);io_valid=1;io_write=wr;io_address=a;io_wdata=d;
   @(posedge clk);while(!io_ready)@(posedge clk);
   @(negedge clk);io_valid=0;
   while(!io_rsp_valid)@(posedge clk);
   r=io_rdata;@(posedge clk);
  end
 endtask
 task automatic out(input [1:0] a,input [7:0] d);reg [7:0] r;begin io(1,a,d,r);end endtask
 task automatic in(input [1:0] a,output [7:0] r);begin io(0,a,8'h00,r);end endtask
 function automatic [7:0] lo(input [7:0] v);lo=v & 8'h0f;endfunction

 // Six back-to-back writes, one per clock, as a CPU OUT burst (2.1 step 3).
 reg [7:0] dcb[0:5];
 task automatic send_dcb;
  integer i;
  begin
   for(i=0;i<6;i=i+1)begin
    @(negedge clk);io_valid=1;io_write=1;io_address=0;io_wdata=dcb[i];
    @(posedge clk);while(!io_ready)@(posedge clk);
   end
   @(negedge clk);io_valid=0;
  end
 endtask
 task automatic set_dcb(input [7:0] op,input bit drv,input [4:0] hd,input [9:0] cyl,input [5:0] sec,input [7:0] cnt,input [7:0] ctl);
  begin dcb[0]=op;dcb[1]={2'b00,drv,hd};dcb[2]={cyl[9:8],sec};dcb[3]=cyl[7:0];dcb[4]=cnt;dcb[5]=ctl;end
 endtask

 // BIOS-like command issue: select, mask, wait for 0Dh, DCB, REQ must be 0.
 task automatic issue(input [7:0] m);
  reg [7:0] s;integer n;
  begin
   out(2,8'h00);out(3,m);
   n=0;in(1,s);while(lo(s)!=ST_CMD && n<100)begin in(1,s);n=n+1;end
   check(lo(s)==ST_CMD,"command phase 0Dh");
   send_dcb();
   in(1,s);check(s[0]==0,"REQ clear right after the DCB");
  end
 endtask
 // Completion by interrupt (mask bit 1 set): wait bit 5, read the byte.
 task automatic finish_irq(output [7:0] c);
  reg [7:0] s;integer n;
  begin
   n=0;in(1,s);while(!s[5] && n<20000000)begin in(1,s);n=n+1;end
   check(s[5] && irq5,"IRQ and status bit 5");
   check(lo(s)==ST_STAT,"status phase value");
   in(0,c);in(1,s);check(s==8'h00,"idle after completion");check(!irq5,"IRQ clears with the completion byte");
   out(3,8'h00);
  end
 endtask
 // Completion by polling REQ (mask 0).
 task automatic finish_req(output [7:0] c);
  reg [7:0] s;integer n;
  begin
   n=0;in(1,s);while(!(s[0] && s[1] && s[2]==!CD) && n<2000000)begin in(1,s);n=n+1;end
   check(lo(s)==ST_STAT,"status phase by REQ");check(!irq5,"no IRQ with mask bit 1 clear");
   in(0,c);in(1,s);check(s==8'h00,"idle after completion");
  end
 endtask
 task automatic wait_req(output [7:0] s);
  integer n;begin n=0;in(1,s);while(!s[0] && n<1000000)begin in(1,s);n=n+1;end end
 endtask
 // Request Sense: four PIO bytes.
 reg [7:0] sense[0:3];
 task automatic request_sense;
  reg [7:0] s,c;integer i;
  begin
   set_dcb(8'h03,0,0,0,0,0,0);issue(8'h00);
   for(i=0;i<4;i=i+1)begin wait_req(s);check(lo(s)==ST_IN,"sense phase value");in(0,c);sense[i]=c;end
   finish_req(c);check(c==8'h00,"sense completion");
`ifdef VERBOSE
   $display("sense %h %h %h %h",sense[0],sense[1],sense[2],sense[3]);
`endif
  end
 endtask
 task automatic init_drive(input bit drv,input [10:0] cyls,input [4:0] heads);
  reg [7:0] s,c;reg [7:0] p[0:7];integer i,t0,t1;
  begin
   p[0]={5'd0,cyls[10:8]};p[1]=cyls[7:0];p[2]={3'd0,heads};p[3]=0;p[4]=8'h80;p[5]=0;p[6]=8'h40;p[7]=8'h0b;
   set_dcb(8'h0c,drv,0,0,0,0,0);
   out(2,8'h00);out(3,8'h00);in(1,s);check(lo(s)==ST_CMD,"command phase");
   send_dcb();t0=$time;
   in(1,s);check(s[0]==0,"REQ clear after DCB of 0Ch");
   wait_req(s);t1=$time;
   check((t1-t0)/10>=QUIET,"REQ quiet time after byte 6");
   for(i=0;i<8;i=i+1)begin wait_req(s);check(lo(s)==ST_OUT,"parameter phase value");out(0,p[i]);end
   // The BIOS polls for I/O, then reads the completion byte.
   in(1,s);while(!s[1])in(1,s);
   in(0,c);check(c=={2'b00,drv,5'b0},"init completion");
`ifdef VERBOSE
   $display("init completion %h",c);
`endif
  end
 endtask
 task automatic simple(input [7:0] op,input bit drv,output [7:0] c);
  begin set_dcb(op,drv,0,0,0,0,8'h05);issue(8'h02);finish_irq(c);end
 endtask
 function automatic integer lba_of(input integer cyl,input integer hd,input integer sec,input integer heads);
  lba_of=(cyl*heads+hd)*17+sec;
 endfunction

 integer i,j,k,base,t0,t1,n;reg [7:0] s,c;reg ok;reg [31:0] e;
 integer seek_original,read_original,seek_fast,read_fast;
 initial begin
  for(i=0;i<SECTORS*512;i=i+1)image[i]=(i*7+i/512)&255;
  repeat(5)@(posedge clk);reset=0;repeat(5)@(posedge clk);

  // ---------------------------------------------------- idle, switches, 323h
  in(1,s);check(s==8'h00,"idle status 00h");
  drive_type=2'd2;in(2,s);check(s==8'hfb,"switches drive 0 index 2, drive 1 index 3");drive_type=2'd0;
  in(2,s);check(s==8'hf3,"switches drive 0 index 0");
  in(3,s);check(s==8'hff,"323h reads FFh");
  in(0,s);check(s==8'hff,"320h idle reads FFh");

  // ---------------------------------------------------- select, command phase, quiet
  out(2,0);in(1,s);check(s==8'h0d,"select gives 0Dh");
  out(1,0);in(1,s);check(s==8'h00,"reset from command phase");

  // ---------------------------------------------------- diagnostics, init both drives
  simple(8'he0,0,c);check(c==8'h00,"RAM diagnostic");
  simple(8'he4,0,c);check(c==8'h00,"controller diagnostic");
  simple(8'h00,0,c);check(c==8'h00,"test drive ready");
  init_drive(0,11'd306,5'd4);
  init_drive(1,11'd306,5'd4);
  simple(8'h01,0,c);check(c==8'h00,"recalibrate");
  simple(8'h00,1,c);check(c==8'h22,"drive 1 not ready: error bit and drive bit");
  request_sense();check(sense[0]==8'h84 && sense[1]==8'h20,"sense: drive not ready, drive 1");
  request_sense();check(sense[0]==8'h00,"sense cleared after it was read");

  // ---------------------------------------------------- invalid opcodes
  for(k=0;k<6;k=k+1)begin
   case(k)0:c=8'h02;1:c=8'h09;2:c=8'he1;3:c=8'he2;4:c=8'h10;default:c=8'hff;endcase
   set_dcb(c,0,0,0,0,0,0);issue(8'h02);finish_irq(s);check(s==8'h02,"invalid opcode error bit");
   request_sense();check(sense[0]==8'h20,"sense type 2 code 0");
  end

  // ---------------------------------------------------- sector buffer by DMA (512)
  for(i=0;i<512;i=i+1)mem[i]=i^8'h5a;
  set_dcb(8'h0f,0,0,0,0,1,0);dma_start(0,512,1);issue(8'h03);finish_irq(c);
  check(c==8'h00 && dma_done==512,"write sector buffer, 512 DMA bytes");dma_run=0;
  set_dcb(8'h0e,0,0,0,0,1,0);dma_start(1024,512,0);issue(8'h03);finish_irq(c);
  ok=1;for(i=0;i<512;i=i+1)if(mem[1024+i]!=((i^8'h5a)&255))ok=0;
  check(c==8'h00 && dma_done==512 && ok,"read sector buffer returns the same 512 bytes");dma_run=0;

  // ---------------------------------------------------- PIO buffer read with mask 0, REQ per byte
  set_dcb(8'h0e,0,0,0,0,1,0);issue(8'h00);ok=1;
  for(i=0;i<512;i=i+1)begin wait_req(s);if(lo(s)!=ST_IN || s[4])ok=0;in(0,c);if(c!=((i^8'h5a)&255))ok=0;end
  check(ok,"PIO read buffer, no DRQ with mask 0");finish_req(c);check(c==0,"PIO completion");

  // ---------------------------------------------------- read, multi-sector across head and cylinder
  // Start at C0 H3 S10: 7 sectors on H3, then C1 H0 S0.. (20 sectors).
  set_dcb(8'h08,0,3,0,10,20,8'h05);dma_start(0,20*512,0);issue(8'h03);finish_irq(c);
  ok=1;base=lba_of(0,3,10,4);
  for(i=0;i<20*512;i=i+1)if(mem[i]!=image[base*512+i])ok=0;
  check(c==8'h00 && dma_done==20*512 && ok,"read 20 sectors across head and cylinder");dma_run=0;
  check(base+19==lba_of(1,0,12,4),"bench address arithmetic");

  // ---------------------------------------------------- write, multi-sector across head
  for(i=0;i<3*512;i=i+1)mem[i]=(i*13+1)&255;
  set_dcb(8'h0a,0,0,5,16,3,8'h05);dma_start(0,3*512,1);issue(8'h03);finish_irq(c);
  base=lba_of(5,0,16,4);ok=1;for(i=0;i<3*512;i=i+1)if(image[base*512+i]!=((i*13+1)&255))ok=0;
  check(c==8'h00 && dma_done==1536 && ok,"write 3 sectors C5 H0 S16 -> H1 S1");dma_run=0;
  check(order_errors==0,"sector writes in offset order");

  // ---------------------------------------------------- read long / write long (516 per sector)
  for(i=0;i<2*516;i=i+1)mem[i]=((i*i*7)^(i>>2)^8'h5a)&255;
  set_dcb(8'he6,0,1,2,3,2,8'h05);dma_start(0,2*516,1);issue(8'h03);finish_irq(c);
  check(c==8'h00 && dma_done==1032,"write long, 2 x 516 DMA bytes");dma_run=0;
  base=lba_of(2,1,3,4);ok=1;
  for(j=0;j<2;j=j+1)for(i=0;i<512;i=i+1)if(image[(base+j)*512+i]!=((((j*516+i)*(j*516+i)*7)^((j*516+i)>>2)^8'h5a)&255))ok=0;
  check(ok,"write long stores the 512 data bytes of each sector");
  set_dcb(8'he5,0,1,2,3,2,8'h05);dma_start(4096,2*516,0);issue(8'h03);finish_irq(c);
  ok=1;n=0;
  for(j=0;j<2;j=j+1)begin
   e=0;for(i=0;i<512;i=i+1)begin if(mem[4096+j*516+i]!=image[(base+j)*512+i])ok=0;e[(i%4)*8+:8]=e[(i%4)*8+:8]^image[(base+j)*512+i];end
   for(i=0;i<4;i=i+1)if(mem[4096+j*516+512+i]!=e[i*8+:8])ok=0;
   if(e!=0)n=1;                                    // the bench data must give some non-zero check bytes
  end
  check(c==8'h00 && dma_done==1032 && ok && n==1,"read long: 512 data + 4 check bytes per sector");dma_run=0;
  set_dcb(8'h08,0,1,2,3,2,8'h05);dma_start(0,1024,0);issue(8'h03);finish_irq(c);
  check(c==8'h00,"read after write long has no error");dma_run=0;

  // ---------------------------------------------------- verify, seek, recalibrate
  n=media_reads;set_dcb(8'h05,0,0,1,0,17,8'h05);issue(8'h02);finish_irq(c);
  check(c==8'h00 && media_reads-n==17*512,"verify reads 17 sectors, no data phase");
  n=media_reads;set_dcb(8'h05,0,0,0,0,0,8'h05);issue(8'h02);finish_irq(c);
  check(c==8'h00 && media_reads-n==256*512,"verify with block count 0 covers 256 sectors");
  n=seeks;set_dcb(8'h0b,0,2,100,0,0,8'h05);issue(8'h02);finish_irq(c);
  check(c==8'h00 && seeks==n+1,"seek to C100 with one seek event");
  set_dcb(8'h0b,0,0,306,0,0,8'h05);issue(8'h02);finish_irq(c);check(c==8'h02,"seek beyond cylinders");
  request_sense();check(sense[0]==8'ha1 && sense[3]==8'h32 && sense[2][7:6]==2'b01,"sense illegal address with cylinder 306");
  n=seeks;simple(8'h01,0,c);check(c==8'h00 && seeks==n+1,"recalibrate back to C0");

  // ---------------------------------------------------- illegal addresses, not found, errors
  set_dcb(8'h08,0,0,0,17,1,8'h05);issue(8'h03);finish_irq(c);check(c==8'h02,"sector 17 illegal");
  request_sense();check(sense[0]==8'ha1,"sense 21h, address valid");
  set_dcb(8'h08,0,4,0,0,1,8'h05);issue(8'h03);finish_irq(c);check(c==8'h02,"head 4 illegal");
  set_dcb(8'h08,0,0,200,0,1,8'h05);issue(8'h03);finish_irq(c);check(c==8'h02,"beyond the image: error");
  request_sense();check(sense[0]==8'h94 && sense[3]==200,"sense 14h sector not found");
  error_lba=lba_of(3,0,2,4);
  set_dcb(8'h08,0,0,3,0,4,8'h05);dma_start(0,4*512,0);issue(8'h03);finish_irq(c);dma_run=0;
  check(c==8'h02 && dma_done==2*512,"read stops at the failing sector");
  request_sense();check(sense[0]==8'h91 && sense[2]==8'h02 && sense[3]==3,"sense 11h at C3 H0 S2");
  set_dcb(8'h0a,0,0,3,2,1,8'h05);dma_start(0,512,1);issue(8'h03);finish_irq(c);dma_run=0;
  check(c==8'h02,"write error");request_sense();check(sense[0]==8'h83,"sense 03h write fault");
  error_lba=-1;
  write_protected=1;
  set_dcb(8'h0a,0,0,3,2,1,8'h05);dma_start(0,512,1);issue(8'h03);finish_irq(c);dma_run=0;
  check(c==8'h02 && dma_done==0,"write to a protected image fails before data");
  request_sense();check(sense[0]==8'h83,"protected: write fault");
  set_dcb(8'h06,0,0,4,0,3,8'h05);issue(8'h02);finish_irq(c);check(c==8'h02,"format on a protected image");
  write_protected=0;
  request_sense();check(sense[0]==8'h83,"protected format: write fault");

  // ---------------------------------------------------- format track, format bad track
  n=media_writes;set_dcb(8'h06,0,2,4,9,3,8'h05);issue(8'h02);finish_irq(c);
  base=lba_of(4,2,0,4);ok=1;for(i=0;i<17*512;i=i+1)if(image[base*512+i]!=8'h6c)ok=0;
  check(c==8'h00 && ok && media_writes-n==17*512,"format track fills 17 sectors with 6Ch");
  check(image[(base-1)*512+511]!=8'h6c || image[(base+17)*512]!=8'h6c,"format track stays on its track");
  set_dcb(8'h07,0,3,4,0,3,8'h05);issue(8'h02);finish_irq(c);check(c==8'h00,"format bad track accepted");
  request_sense();check(sense[0]==8'h80 && sense[1]==8'h00 && sense[3]==5,"sense address one track beyond the format");

  // ---------------------------------------------------- format drive on a small geometry
  init_drive(0,11'd4,5'd2);
  n=media_writes;set_dcb(8'h04,0,1,2,0,3,8'h05);issue(8'h02);finish_irq(c);
  base=lba_of(2,1,0,2);ok=1;for(i=base*512;i<lba_of(4,0,0,2)*512;i=i+1)if(image[i]!=8'h6c)ok=0;
  check(c==8'h00 && ok && media_writes-n==3*17*512,"format drive from C2 H1 to the last cylinder");
  simple(8'he3,0,c);check(c==8'h00,"drive diagnostic");
  init_drive(0,11'd306,5'd4);

  // ---------------------------------------------------- burst length, missing drive
  set_dcb(8'h0d,0,0,0,0,0,0);issue(8'h00);wait_req(s);check(lo(s)==ST_IN,"burst length phase");in(0,c);check(c==0,"burst length 0");
  finish_req(c);check(c==0,"burst completion");
  media_present=0;
  simple(8'h00,0,c);check(c==8'h02,"no media: test drive ready fails");
  request_sense();check(sense[0]==8'h84,"no media: drive not ready");
  simple(8'h01,0,c);check(c==8'h02,"no media: recalibrate fails at once");
  set_dcb(8'h08,0,0,0,0,1,8'h05);dma_start(0,512,0);issue(8'h03);finish_irq(c);dma_run=0;check(c==8'h02 && dma_done==0,"no media: read fails");
  init_drive(0,11'd306,5'd4);
  init_drive(1,11'd306,5'd4);
  simple(8'he0,0,c);check(c==8'h00,"no media: RAM diagnostic succeeds");
  media_present=1;

  // ---------------------------------------------------- DRQ/IRQ mask
  set_dcb(8'h08,0,0,0,0,1,8'h05);dma_start(0,512,0);issue(8'h02);
  wait_req(s);check(!drq3,"no DRQ with mask bit 0 clear");
  check(s[0] && lo(s)==ST_IN && !s[4],"data ready, REQ set, DRQ bit clear");
  out(3,8'h03);finish_irq(c);check(c==8'h00 && dma_done==512,"DRQ after the mask enables it");dma_run=0;
  set_dcb(8'h00,0,0,0,0,0,8'h05);issue(8'h01);
  repeat(QUIET+400)@(posedge clk);check(!irq5,"no IRQ with mask bit 1 clear");
  in(1,s);check(lo(s)==ST_STAT && !s[5],"status phase without bit 5");
  out(3,8'h02);check(irq5,"IRQ once mask bit 1 is set");
  out(3,8'h00);check(!irq5,"mask write clears IRQ");
  in(0,c);check(c==0,"completion read");

  // ---------------------------------------------------- reset mid-command
  media_latency=40;
  set_dcb(8'h08,0,0,7,0,4,8'h05);dma_start(0,4*512,0);issue(8'h03);
  while(dma_done<700)@(posedge clk);
  out(1,0);dma_run=0;in(1,s);check(s==8'h00 && !irq5 && !drq3,"reset mid-read: idle, no IRQ/DRQ");
  // No mask write: the reset left it at 00h, so no DRQ.
  set_dcb(8'h08,0,0,7,0,1,8'h05);out(2,0);in(1,s);send_dcb();
  wait_req(s);check(lo(s)==ST_IN && !drq3 && !s[4],"mask cleared by reset");
  out(1,0);
  media_latency=600;                               // the response arrives during the next command
  set_dcb(8'h08,0,1,7,5,1,8'h05);dma_start(0,512,0);issue(8'h03);
  repeat(3)@(posedge clk);while(!media_valid)@(posedge clk);@(posedge clk);
  out(1,0);dma_run=0;                              // a back-end request is in flight
  set_dcb(8'h08,0,2,7,0,2,8'h05);dma_start(0,1024,0);issue(8'h03);finish_irq(c);dma_run=0;
  base=lba_of(7,2,0,4);ok=1;for(i=0;i<1024;i=i+1)if(mem[i]!=image[base*512+i])ok=0;
  check(c==8'h00 && ok,"after a reset with a request in flight, data stays aligned");
  media_latency=2;

  // ---------------------------------------------------- back-end time-out
  check(!media_fault,"no fault so far");
  hang=1;set_dcb(8'h08,0,0,8,0,1,8'h05);dma_start(0,512,0);issue(8'h03);finish_irq(c);dma_run=0;
  check(c==8'h02 && media_fault,"back-end time-out: error and media_fault");

  // The response to the timed-out read comes during the next read.
  media_latency=50;base=lba_of(9,0,0,4);
  answer_late(~image[base*512],0);
  set_dcb(8'h08,0,0,9,0,1,8'h05);dma_start(0,512,0);issue(8'h03);finish_irq(c);dma_run=0;media_latency=2;
  ok=1;for(i=0;i<512;i=i+1)if(mem[i]!=image[base*512+i])ok=0;
  check(late_sent==1 && c==8'h00 && ok,"late read response is not data of the next read");

  // The response to a timed-out write, after a port reset, during a read.
  hang=1;set_dcb(8'h0a,0,0,10,0,1,8'h05);dma_start(0,512,1);issue(8'h03);finish_irq(c);dma_run=0;
  check(c==8'h02,"write time-out: error");request_sense();check(sense[0]==8'h84,"write time-out: drive not ready");
  out(1,0);media_latency=50;answer_late(~image[base*512],0);
  set_dcb(8'h08,0,0,9,0,1,8'h05);dma_start(0,512,0);issue(8'h03);finish_irq(c);dma_run=0;media_latency=2;
  ok=1;for(i=0;i<512;i=i+1)if(mem[i]!=image[base*512+i])ok=0;
  check(late_sent==2 && c==8'h00 && ok,"late write response is not data of the next read");

  // A late response with an error does not fail the next write.
  hang=1;set_dcb(8'h08,0,0,8,0,1,8'h05);dma_start(0,512,0);issue(8'h03);finish_irq(c);dma_run=0;
  check(c==8'h02,"second read time-out");
  media_latency=50;last_write_offset=511;order_errors=0;late_limit=5000;answer_late(8'h00,3'd1);
  for(i=0;i<512;i=i+1)mem[i]=(i*11+3)&255;
  set_dcb(8'h0a,0,0,11,0,1,8'h05);dma_start(0,512,1);issue(8'h03);finish_irq(c);dma_run=0;media_latency=2;
  base=lba_of(11,0,0,4);ok=1;for(i=0;i<512;i=i+1)if(image[base*512+i]!=((i*11+3)&255))ok=0;
  check(late_sent==3 && c==8'h00 && ok && order_errors==0,"late error is not the result of the next write");
  late_limit=1500;

  // The response comes with the controller idle.
  hang=1;set_dcb(8'h08,0,0,8,0,1,8'h05);dma_start(0,512,0);issue(8'h03);finish_irq(c);dma_run=0;
  out(1,0);answer_late(8'h00,0);while(late_sent!=4)@(posedge clk);
  set_dcb(8'h08,0,0,11,0,1,8'h05);dma_start(4096,512,0);issue(8'h03);finish_irq(c);dma_run=0;
  ok=1;for(i=0;i<512;i=i+1)if(mem[4096+i]!=((i*11+3)&255))ok=0;
  check(c==8'h00 && ok,"reads work once the late response has arrived");

  // No response at all: each command ends with an error in bounded time, a
  // port reset does not send another request, a bus reset recovers.
  hang=1;set_dcb(8'h08,0,0,8,0,1,8'h05);dma_start(0,512,0);issue(8'h03);finish_irq(c);dma_run=0;
  @(negedge clk);hang=0;busy=0;out(1,0);n=media_reads;
  repeat(TIMEOUT-700)@(posedge clk);               // the limit starts again with the command
  set_dcb(8'h08,0,0,9,0,1,8'h05);dma_start(0,512,0);out(2,0);out(3,3);send_dcb();t0=$time;finish_irq(c);t1=$time;dma_run=0;
  check(c==8'h02 && (t1-t0)/10>=TIMEOUT && media_reads==n,"lost response: next command times out, no new request");
  reset=1;@(posedge clk);@(posedge clk);reset=0;@(posedge clk);
  check(!media_fault,"bus reset clears media_fault");
  init_drive(0,11'd306,5'd4);
  set_dcb(8'h08,0,0,11,0,1,8'h05);dma_start(4096,512,0);issue(8'h03);finish_irq(c);dma_run=0;
  ok=1;for(i=0;i<512;i=i+1)if(mem[4096+i]!=((i*11+3)&255))ok=0;
  check(c==8'h00 && ok && !media_fault,"bus reset recovers the disk");

`ifdef PERIOD
`ifndef FAST
  // ---------------------------------------------------- period timing
  simple(8'h01,0,c);
  set_dcb(8'h0b,0,0,40,0,0,8'h04);out(2,0);out(3,2);in(1,s);send_dcb();t0=$time;finish_irq(c);t1=$time;
  // 40 steps of 200 us + 15 ms settle at HZ.
  check((t1-t0)/10>=40*(HZ/5000)+HZ/1000*15,"seek time: steps x rate + settle");
  check((t1-t0)/10<40*(HZ/5000)+HZ/1000*15+(HZ/60)/4,"seek time bound");
  seek_original=(t1-t0)/10;
  set_dcb(8'h08,0,0,40,0,17,8'h05);dma_start(0,17*512,0);issue(8'h03);t0=$time;finish_irq(c);t1=$time;dma_run=0;
  // Interleave 3: a full track in three revolutions or more.
  check(c==0 && (t1-t0)/10>=2*(HZ/60) && (t1-t0)/10<=5*(HZ/60),"17 sectors at interleave 3 take about 3 revolutions");
  read_original=(t1-t0)/10;
  set_dcb(8'h06,0,0,40,0,1,8'h05);issue(8'h02);finish_irq(c);check(c==0,"format track interleave 1");
  set_dcb(8'h08,0,0,40,0,2,8'h05);dma_start(0,1024,0);issue(8'h03);t0=$time;finish_irq(c);t1=$time;dma_run=0;
  check(c==0 && (t1-t0)/10>=(HZ/60),"interleave 1: the next sector is missed, one more revolution");

  // ---------------------------------------------------- fast input
  // The same seek and read with fast at 1: same completion, same data, no
  // step, settle or rotation time. Then fast at 0 restores period timing.
  simple(8'h01,0,c);fast=1;n=seeks;
  set_dcb(8'h0b,0,0,40,0,0,8'h04);out(2,0);out(3,2);in(1,s);send_dcb();t0=$time;finish_irq(c);t1=$time;
  seek_fast=(t1-t0)/10;
  check(c==0 && seeks==n+1,"fast seek: same completion, one seek event");
  check(seek_fast<QUIET+1000,"fast seek: no step or settle time");
  set_dcb(8'h08,0,0,40,0,17,8'h05);dma_start(40000,17*512,0);issue(8'h03);t0=$time;finish_irq(c);t1=$time;dma_run=0;
  read_fast=(t1-t0)/10;
  base=lba_of(40,0,0,4);ok=1;for(i=0;i<17*512;i=i+1)if(mem[40000+i]!=image[base*512+i])ok=0;
  check(c==0 && dma_done==17*512 && ok,"fast read: same completion and data");
  // What is left is the bench's own DMA and back-end time per byte.
  check(read_fast*3<read_original,"fast read: no rotational latency or sector time");
  simple(8'h01,0,c);fast=0;
  set_dcb(8'h0b,0,0,40,0,0,8'h04);out(2,0);out(3,2);in(1,s);send_dcb();t0=$time;finish_irq(c);t1=$time;
  check((t1-t0)/10>=40*(HZ/5000)+HZ/1000*15,"fast back to 0: seek time again");
  $display("clocks seek40 original=%0d fast=%0d read17 original=%0d fast=%0d",seek_original,seek_fast,read_original,read_fast);
`endif
`endif

  $display("%0s checks=%0d errors=%0d timing=%0d cd=%0d",errors==0 ? "PASS":"FAIL",checks,errors,TIMING,CD);
  $finish;
 end
 initial begin #(64'd400000000);$display("FAIL: watchdog");$finish;end
endmodule
