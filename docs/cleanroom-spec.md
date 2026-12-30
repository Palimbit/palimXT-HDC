# Clean-room specification: IBM/Xebec-compatible XT fixed disk controller

Status: specification written 2026-12-12; implemented by
`rtl/palim_xt_fixed_disk.sv` (section 11).

This document specifies, from manufacturer documentation only, the behaviour a
new controller must show so that the IBM fixed disk option ROM (the 1985
62X0822 ROM used with the Amstrad PC1512 and PC1640 cores) and DOS can use it.
It is the input for `rtl/palim_xt_fixed_disk.sv`. The controller that the
repository held when this specification was written, an adaptation of an
emulator since removed, was not read while writing it.

## 0. Rules and sources

Clean-room rule followed while writing: no emulator, other core, or existing
controller RTL/test body was opened. Allowed inputs were manufacturer
documents, IBM's published BIOS listing (read as documentation of how the host
drives the card), board photographs, and the port list of the PC1512 adapter
module.

Every fact carries a tag:

- **D** documented: stated in the cited source.
- **I** inferred: derived from a documented source (typically from what the
  IBM BIOS listing does), with the reasoning given.
- **U** unknown: not settled by any source; see section 9.

Sources (all manufacturer publications, retained with SHA-256 and provenance
in the private preservation library, not in this repository):

| Key | Document | Origin | SHA-256 |
|---|---|---|---|
| TR | IBM Personal Computer XT Technical Reference, P/N 1502237, April 1983 | bitsavers.org `pdf/ibm/pc/xt/1502237_PC_XT_Technical_Reference_Apr83.pdf` | `78a2044c65dfba81ca6b3032dfc496bed0a64c29cb2a95e6813e5bb23c39aee1` |
| LST | Same book, Appendix A "Fixed Disk BIOS" listing (ROM 5000059, dated 08/16/82), pages A-84 to A-105 | as TR | as TR |
| OA1 | IBM Technical Reference Options and Adapters, Volume 1, revised April 1984 (with 1986 inserts) | bitsavers.org `pdf/ibm/pc/cards/Technical_Reference_Options_and_Adapters_Volume_1_Apr84.pdf` | `21586244cfbab7cfa47f1c89b63e44c392af03c883eb693c6cd6680c82ccf98c` |
| S1410 | Xebec S1410 Controller manual, P/N 104524 rev C, August 1983 | bitsavers.org `pdf/xebec/Xebec_S1410/104524C_S1410Man_Aug83.pdf` | `790793db296587aef55d0702522a258bc2717fc5b57c9eccb01350c0b6f393a8` |
| S1410A | Xebec S1410A manual, P/N 104478 rev B, February 1984 | bitsavers.org `pdf/xebec/Xebec_S1410/104478B_S1410A_Feb84.pdf` | `877319a4dbcadc9e96bfb7e46d1fa665d3566b19cc40b31441805328a190a5c1` |
| ST412 | Seagate ST506/412 OEM Manual, April 1982 | bitsavers.org `pdf/seagate/mfm/ST-412/ST412_OEMmanual_Apr82.pdf` | `f7449f3c548f990839f1728d29f043db76d714100a1bc807599350cba6275c15` |
| ST506 | Seagate ST506 Product Manual, July 1983 | bitsavers.org `pdf/seagate/mfm/ST-506/ST506_Product_Manual_Jul83.pdf` | `f667ba454e266557fca63d1e701e2dd6b8c6e42408fc9ca4bac632d7689ab253` |
| WD | Western Digital WD1002S-WX2 OEM Manual, 79-000029, July 1985 (an IBM-compatible XT controller) | minuszerodegrees.net `manuals/Western Digital/WD1002S-WX2 - OEM Manual.pdf` | `5a5f557750a0f265fdeac9570df9409ec7e0661ff754941bcecfe89f20967b64` |
| PH | Photographs of the Amstrad HD10 Xebec host adapter (FAB 104277 E-00) and assembly | preservation library | not reproduced here |

Citations give the printed page and, in brackets, the PDF page of the scanned
file, for example `TR 1-191 [PDF 203]`. Listing citations give the printed page
and listing line, for example `LST A-99 l.1186`.

How the sources relate:

- TR/LST describe the IBM Fixed Disk Drive Adapter itself and the 1982 option
  ROM. They are the primary specification of the host interface. **The 1985
  62X0822 ROM that the PC1512/PC1640 cores run is a later revision whose
  listing is not in any source found**; differences are open (section 9).
- S1410/S1410A describe Xebec's SASI controllers. The IBM adapter's command
  classes, opcodes, control byte, sense codes, sector format and interleave
  agree with them, but the IBM adapter uses a cylinder/head/sector DCB and
  returns one completion byte, while the S1410 uses a logical block address and
  returns two (S1410 4.4-4.5, p.18-19 [PDF 21-22]). They are corroborating
  sources only where TR is silent.
- WD documents an IBM-compatible controller register by register. Where it
  agrees with LST it is used as corroboration, never as the sole source for an
  IBM fact.
- The Amstrad HD10 kit is a Xebec SASI host adapter plus an intelligent drive
  (PH: all-TTL adapter with a 28-pin EPROM, IRQ and DRQ/DACK jumper blocks, a
  50-pin external connector, solder side marked "FAB 104277 REV E-00" and
  "10-11-86"). It is **not** the IBM adapter. The owner's decision is to model
  the IBM/Xebec-compatible path that the 62X0822 ROM drives; this
  specification does not claim HD10/HD20 fidelity.

## 1. Host interface

### 1.1 Address decode

| Item | Value | Tag | Source |
|---|---|---|---|
| I/O ports | 320h-323h; A0-A9 decoded; port decoder disabled while AEN is asserted | D | TR 1-191 [PDF 203], 1-192 [PDF 204] |
| ROM window | Full 20-bit decode of C8000h-C9FFFh (the 62X0822 image is 4 KiB) | D (window) | TR 1-192 [PDF 204] |
| System I/O map | 320h-32Fh reserved for the fixed disk; C8000h listed as "Fixed Disk Control" in the memory map | D | TR system I/O and memory maps [PDF 20, 24] |
| Ports 324h-32Fh | The 1982 BIOS can address up to four adapters at offsets 0, 4, 8, 0Ch (PORT_OFF = ((drive OR 1) - 1) * 2) and its exit routine writes 0 to 323h, 327h, 32Bh and 32Fh | D | LST A-92 l.629-633, A-90 l.533-560 |
| Recommendation | Decode exactly 320h-323h (A9..A2 = 0C8h); do not alias 324h-32Fh | I | a single card answers only at offset 0; aliasing would make drives 82h-87h hit this card |

The PC1512 glue already decodes `io_address[9:2] == 8'hC8` and passes
`io_address[1:0]`; the PC1640 core uses its own `hd_decode`. Both connect the
same port list (section 8).

### 1.2 Port functions

| Port | Read | Write | Tag | Source |
|---|---|---|---|---|
| 320h | Data from controller (data bytes, sense bytes, completion status byte) | Data to controller (DCB bytes, parameter bytes, data bytes) | D | TR 1-191 [PDF 203]; LST A-86 l.155-165 |
| 321h | Controller hardware status (section 1.3), readable at any time | Controller reset (data ignored) | D | TR 1-191; LST A-86 l.156, l.162 |
| 322h | Configuration switches (section 1.6); TR says "Reserved" | Generate controller-select pulse (data ignored) | D | LST A-86 l.158 ("READ CONFIGURATION SWITCHES"); TR 1-191 |
| 323h | Not used | DMA and interrupt mask register (section 1.4) | D | TR 1-191; LST A-86 l.159, l.164 |

Value read from 323h: **U**. Recommendation: return FFh (floating bus).

### 1.3 Hardware status register (read 321h)

TR 1-179/1-181 [PDF 191, 193] describes "a status register" without a bit
map. The bit map comes from the BIOS equates and use, corroborated by WD:

| Bit | Name | Meaning (1 = asserted) | Tag | Source |
|---|---|---|---|---|
| 7-6 | - | Not used | I | WD Table 5-3, p.5-2 [PDF 26]; LST never tests them |
| 5 | IRQ | Interrupt pending (completion status ready and interrupts enabled) | D for WD, I for IBM | WD Table 5-3; LST A-103 l.1516-1521 polls `AND 20h / CMP 20h` "DID INTERRUPT OCCUR" |
| 4 | DRQ | DMA request pending | D for WD, U for IBM | WD Table 5-3; LST never tests it |
| 3 | BUSY | Controller selected / executing | D | LST A-86 l.170 `R1_BUSY EQU 00001000B` |
| 2 | C/D | Command/data phase bit; reads 1 in the command phase (polarity discussion below) | D (name, command-phase value) | LST A-86 l.171 `R1_BUS` "COMMAND/DATA BIT"; LST A-99 l.1186-1190 (command phase must read 0Dh) |
| 1 | I/O | 1 = controller to host (input to CPU), 0 = host to controller | D | LST A-86 l.172 `R1_IOMODE` "MODE BIT"; WD Table 5-3 |
| 0 | REQ | Controller ready for the next byte on port 320h | D | LST A-86 l.173 `R1_REQ`; LST A-101/102 l.1379-1392 (HD_WAIT_REQ) |

Phase encodings the BIOS relies on (bits 3..0, with bits 7..4 masked):

| Phase | BUSY C/D I/O REQ | Value | Tag | Source |
|---|---|---|---|---|
| Idle | 0 0 0 0 | 0h | I | LST A-89 l.383-388: after reset the BIOS requires bit 1 = 0; LST A-88 l.316-320: low nibble must not read 0Fh |
| Command, byte wanted | 1 1 0 1 | 0Dh | D | LST A-99 l.1186-1190: `AND AL,0Fh` then `CMP AL, R1_BUSY OR R1_BUS OR R1_REQ` |
| Data to controller (parameters, PIO out) | 1 0 0 1 | 09h | I | see below |
| Data to host (sense, burst length) | 1 0 1 1 | 0Bh | I | see below |
| Status byte to host | 1 1 1 1 | 0Fh | I | see below |

Polarity of bit 2. The 1982 BIOS fixes bit 2 = 1 in the command phase. On
the SASI side the controller drives active-low lines BUSY-, C-/D (low =
command or status), I-/O (low = controller to host) and REQ- (S1410 Tables
4-1..4-3 p.13-14 [PDF 16-17]). The IBM bits 3, 1 and 0 are active-high
versions of BUSY-, I-/O and REQ- (bit 1 = 1 means "status input mode", LST
A-97 l.1006). Reading bit 2 the same way, as the inverted C-/D line, gives
1 = command or status, 0 = data, which matches the documented 0Dh; the table
above follows that rule (**I**). WD Table 5-3 states the opposite
(0 = command or status, 1 = data), which cannot hold for a card that runs the
IBM BIOS command-phase test, so WD is not followed on this bit. No 1982 BIOS
path tests bit 2 outside the command phase (it tests BUSY only through the
0Dh compare, plus REQ, I/O and IRQ). **The 62X0822 ROM may test more**;
settle with the black-box run in section 9 (Q1).

### 1.4 DMA and interrupt mask register (write 323h)

| Bit | Meaning | Tag | Source |
|---|---|---|---|
| 0 | DRQ enable: DRQ3 may be asserted only when set | I (IBM), D (WD) | LST A-99 l.1156 (DMA commands pass AL = 03h), A-98 l.1146 (non-DMA commands pass 02h), A-100 l.1252 (sense passes 00h); WD 5.2.4 p.5-3 [PDF 27] "DRQEN" |
| 1 | IRQ enable: IRQ5 may be asserted only when set | I (IBM), D (WD) | same; WD "IRQEN" |
| 7-2 | Not used | I | WD 5.2.4 |

The BIOS writes the mask immediately after the select pulse and before the
first DCB byte (LST A-99 l.1180-1183), and writes 00h after reading the
completion byte (LST A-103 l.1531-1533) and on exit (DSBL, LST A-90).

### 1.5 Select, reset

- **Select (write 322h)** **D**: "generates the controller-select pulse"
  (TR 1-179, 1-191). The controller then asserts BUSY and requests the first
  DCB byte (LST A-99 l.1180-1190; S1410 4.3.1 p.15-16 [PDF 18-19] for the
  underlying SASI selection; WD 5.2.3 p.5-3 says the data byte is ignored).
  If BUSY|C/D|REQ do not appear within 65 536 polls the BIOS reports 80h
  (time-out) (LST A-99 l.1191-1194).
- **Reset (write 321h)** **D**: controller reset (TR 1-191). Bus RESET
  "forces the disk controller to its initial power-up condition" (TR 1-192
  [PDF 204]). S1410: reset clears any status and deactivates all drive
  signals (S1410 p.15 [PDF 18]).
- After a port reset the BIOS polls 321h up to 256 times until bit 1 (I/O)
  reads 0, then considers the reset good (LST A-88/89 l.377-394, A-93
  l.688-696). POST retries the reset up to 37 times (LST A-87 l.252-257).
  **I**: the controller must show I/O = 0 within a few polls of a reset, and
  must accept a select soon after (the next command is issued immediately).
- State after reset **I**: BUSY = 0, REQ = 0, IRQ = 0, DRQ = 0, mask register
  = 00h, any command aborted. Drive parameters after reset: **U** for IBM
  (S1410 4.5.15 p.27 [PDF 30] gives power-up defaults 153 cyl, 4 heads, RWC
  128, precomp 64, ECC 11). The BIOS always re-issues Initialize Drive
  Characteristics for both drives after a reset (DISK_RESET jumps to INIT_DRV,
  LST A-93 l.697-698), so defaults only matter for software that skips it.
- Self-test after reset: **U** (S1410 does not say; WD's WD1015-14 does,
  WD 5.2.2). The BIOS runs diagnostics explicitly at POST (section 6).

### 1.6 Configuration switches (read 322h)

| Item | Value | Tag | Source |
|---|---|---|---|
| Bits 3-2 | Drive 0 table index | D | LST A-104 l.1595-1612 (SW2_OFFS: drive 0 shifts right by 2, then `AND 03h`, then `SHL 4` = 16-byte table entry) |
| Bits 1-0 | Drive 1 table index | D | same |
| Polarity | Switch ON reads 0 | I | LST A-95 l.853-870 translation table: switches 1/3 ON and 2/4 ON give entry 0; 1/3 OFF and 2/4 OFF give entry 3 |
| Switch to bit | Bit 3 = switch 1, bit 2 = switch 2 (drive 0); bit 1 = switch 3, bit 0 = switch 4 (drive 1) | I | same table: switch 1/3 is the high bit of the entry |
| Bits 7-4 | Masked by the BIOS | U | - |
| Read guard | SW2_OFFS reads 321h after 322h and fails if bit 1 (I/O) is set | D | LST A-104 l.1599-1603 |
| WD corroboration | 4-bit code in bits 0-3, two LSBs for drive 1, two MSBs for drive 0 | D (WD) | WD 5.2.3 p.5-3 [PDF 27] |

The core's `drive_type[1:0]` input supplies the drive-0 index. Specification:
`read 322h = {4'b1111 (U, see Q4), drive_type[1:0], 2'b11 (drive 1 = entry 3 unless a second drive is configured)}`.
The upper nibble value is open (Q4).

### 1.7 DMA channel 3 and IRQ5

| Item | Behaviour | Tag | Source |
|---|---|---|---|
| DRQ3 | Asserted when data is available to or from the controller under DMA; stays active until DACK3 | D | TR 1-192 [PDF 204] |
| DMA mode | BIOS programs single transfers: 47h (channel 3, device to memory) for reads, 4Bh (memory to device) for writes | D | LST A-86 l.175-176 |
| DMA count | block count x 512 - 1, or x 516 - 1 for Read/Write Long | D | LST A-102 l.1438-1456, A-103 l.1458-1470 |
| 64 KiB check | BIOS refuses transfers crossing a 64 KiB boundary with status 09h before sending the DCB | D | LST A-103 l.1474-1476, A-99 l.1150-1151 |
| Order | Program DMA, send DCB with mask 03h, then unmask DMA channel 3 (`OUT 0Ah, 03h`), unmask IRQ5 in the 8259, wait | D | LST A-99 l.1153-1165 |
| IRQ5 | "asserted by the controller when enabled to interrupt the system board on the return ending status byte" | D | TR 1-192 [PDF 204]; TR 1-181 [PDF 193] "the controller sends an interrupt when it is ready to transfer the status byte" |
| Handler | Sends EOI, disables DMA channel 3 (`OUT 0Ah, 07h`), masks IRQ5 at the 8259 | D | LST A-104 l.1541-1551 |
| Completion | BIOS polls 321h bit 5 until set (time-out from the parameter table), reads the status byte from 320h without waiting for REQ, keeps bit 1 as the error flag, then writes 00h to 323h | D | LST A-103 l.1499-1533 |
| IRQ deassertion | **I**: IRQ5 and status bit 5 clear when the completion byte is read and/or when the mask is written with bit 1 = 0; the BIOS does both, in that order | I | LST A-103 l.1527-1533 |
| DRQ with DACK only | DRQ3 must not depend on AEN-qualified port decode: DMA cycles do not address 320h (AEN asserted) | D | TR 1-191/1-192 |

## 2. Command protocol

### 2.1 Phases and handshake (as the host sees them)

1. **Select** `OUT 322h`; **mask** `OUT 323h, m`. (LST A-99 l.1180-1183)
2. **Wait for command phase**: poll 321h until `(status AND 0Fh) = 0Dh`.
   (LST A-99 l.1186-1194)
3. **Send DCB**: six `OUT 320h` with **no REQ check between bytes**
   (LST A-99 l.1196-1202). **I**: the controller must accept six back-to-back
   writes at CPU speed; each write must be latched even if REQ has not been
   re-asserted. The S1410 needs ACK/REQ per byte with REQ within 10 us
   (S1410 4.3.2 p.17 [PDF 20]); the IBM adapter's hardware must make that
   invisible to the host.
4. **Post-DCB check**: read 321h once; **if REQ is set the BIOS fails the
   command with 20h** (LST A-99 l.1204-1209). **I**: REQ must be clear at
   the first status read after the sixth byte, even for commands that will
   then request parameter or data bytes (Initialize Drive Characteristics,
   PIO buffer commands). The interval between the sixth `OUT` and that `IN`
   is a near CALL/CALL/INC/RET sequence plus `IN`, about 10-20 us at
   4.77-8 MHz. Specification: hold REQ low for a configurable minimum
   after the last DCB byte (default 100 us, see section 5).
5. **Data phase**:
   - DMA commands: the controller asserts DRQ3 per byte (single mode) when
     mask bit 0 is set. (TR 1-192)
   - PIO input (Request Sense, Read ECC Burst): the host waits for REQ, then
     reads 320h, once per byte (LST A-100 l.1255-1264, A-101 l.1334-1346).
   - PIO output (Initialize Drive Characteristics): the host waits for REQ,
     then writes 320h, once per byte (LST A-97 l.1025-1032).
6. **Status phase**: the controller presents one completion byte; with mask
   bit 1 set it raises IRQ5 and status bit 5. The host reads 320h.
   Completion of the read ends the command: "Busy from the disk controller
   is unasserted when the byte is transferred" (TR 1-181 [PDF 193]).
   For commands issued with mask 00h the host waits for REQ before reading
   the status byte (LST A-100 l.1265-1270). After Initialize Drive
   Characteristics the host instead polls until I/O (bit 1) is set, then
   reads the status byte (LST A-97 l.1002-1018).
7. **Idle**: BUSY = 0, all phase bits 0.

The IBM adapter returns **one** completion byte (TR 1-181). The S1410's second
"last status" zero byte (S1410 Fig. 4-5a p.19 [PDF 22]) must **not** be
visible to the host: no BIOS path reads a second byte. **I**.

### 2.2 Completion status byte

| Bit | Meaning | Tag | Source |
|---|---|---|---|
| 1 | Error occurred during the command | D | TR 1-181 [PDF 193]; S1410 Fig. 4-5a |
| 5 | Drive (logical unit) number of the command | D | TR 1-181 |
| others | 0 | D | TR 1-181 |

### 2.3 Device control block (6 bytes)

| Byte | Bits | Content | Tag | Source |
|---|---|---|---|---|
| 0 | 7-5 | Command class (0 or 7) | D | TR 1-185 [PDF 197] |
| 0 | 4-0 | Opcode | D | TR 1-185 |
| 1 | 7-6 | 0 (not used) | D | TR 1-185 |
| 1 | 5 | Drive (0/1) | D | TR 1-185 |
| 1 | 4-0 | Head number | D | TR 1-185; BIOS passes 0-7, unchecked (LST A-84 l.54) |
| 2 | 7-6 | Cylinder bits 9-8 | D | TR 1-185 |
| 2 | 5-0 | Sector number, **0-based** (BIOS sends INT 13h sector - 1: "SECTORS 0-16 FOR CONTROLLER") | D | TR 1-185; LST A-92 l.662 |
| 3 | 7-0 | Cylinder bits 7-0 | D | TR 1-185 |
| 4 | 7-0 | Interleave (format commands) or block count | D | TR 1-185 |
| 5 | 7-0 | Control byte (2.4) | D | TR 1-185/1-186 |

Block count range used by the BIOS: 1-80h (DMA_SETUP rejects 81h and above,
LST A-102 l.1406-1411; Read/Write Long 1-7Fh, LST A-97 l.1059-1063). Count 0:
**U** (Q6). Multi-sector transfers run across sector, head and cylinder
boundaries: **I** from the BIOS accepting up to 128 sectors from any CHS start
(LST A-84 l.61-63) with only 17 sectors per track; the controller must step
sector 0..16, then head, then cylinder, using the head count from Initialize
Drive Characteristics.

### 2.4 Control byte (DCB byte 5)

| Bit | Meaning | Tag | Source |
|---|---|---|---|
| 7 | 1 = disable the four retries on all disk-access commands | D | TR 1-186 [PDF 198] |
| 6 | 0 = on a data ECC error during read, re-read before correcting; 1 = no re-read | D | TR 1-186; S1410 4.8 p.31-32 [PDF 34-35] |
| 5-3 | 0 | D | TR 1-186 |
| 2-0 | Step option: 000 = 3 ms/step (unspecified drive); 001-011 N/A; 100 = 200 us/step; 101 = 70 us/step ("specified by BIOS"); 110, 111 = 3 ms/step | D | TR 1-186 |

The BIOS takes byte 5 from the drive parameter table (offset 8): 00h for
type 0 and 05h for types 1-3 in the 1982 ROM (LST A-95/96, l.876-926;
A-97 l.998-1000).

### 2.5 Command set

Opcodes and DCB layouts are from TR 1-187..1-190 [PDF 199-202]; BIOS use from
LST. "PIO" = programmed I/O through 320h. "Mask" is what the 1982 BIOS writes
to 323h.

| Byte 0 | Command | Uses bytes | Data phase | Mask | Completion / notes | Tag | Source |
|---|---|---|---|---|---|---|---|
| 00h | Test Drive Ready | 1 | none | 02h | Error if drive not ready (type 0 code 4) or still seeking after an overlapped seek (type 0 code 8) | D | TR 1-187, 1-182; S1410A 4.10 p.84 [PDF 91] |
| 01h | Recalibrate | 1, 5 | none | 02h | Step out to track 0; error type 0 code 6 if track 0 not seen after maximum steps | D | TR 1-187, 1-182 |
| 02h | Reserved | - | - | - | Invalid command (type 2 code 0) | D/I | TR 1-187 |
| 03h | Request Sense Status | 1 | PIO in, 4 bytes (2.6) | 00h | Must be issued immediately after an error | D | TR 1-181, 1-187; S1410 4.5.6 p.21 [PDF 24]; LST A-100 l.1246-1270 |
| 04h | Format Drive | 1-5 | none | 02h | Formats from the DCB address to the end of the disk; interleave 1-16 | D | TR 1-187; S1410 4.5.7 p.23-24 [PDF 26-27]; BIOS time-out uses table byte 0Ah (LST A-103 l.1504-1507) |
| 05h | Ready Verify (BIOS name "check track", INT 13h AH=04h) | 1-5 | none | 02h | Reads the addressed sectors and checks ECC without transferring data | D (opcode, block count), I (no transfer) | TR 1-187; LST A-93 l.735-737 |
| 06h | Format Track | 1-5 | none | 02h | Formats one track, clears bad-track flags; interleave 1-16; BIOS zeroes the sector field | D | TR 1-188; S1410 4.5.9 p.24-25; LST A-93 l.744-762 |
| 07h | Format Bad Track | 1-5 | none | 02h | Formats one track with the bad-track flag in every ID field; data fields not written | D | TR 1-188; S1410 4.5.10 p.25 [PDF 28] |
| 08h | Read | 1-5 | DMA to host, count x 512 | 03h | Reads block count sectors | D | TR 1-188; LST A-93 l.715-718 |
| 09h | Reserved | - | - | - | Invalid command | D | TR 1-188 |
| 0Ah | Write | 1-5 | DMA from host, count x 512 | 03h | Writes block count sectors | D | TR 1-188; LST A-93 l.725-728 |
| 0Bh | Seek | 1-3, 5 | none | 02h | Positions to the cylinder; with buffered-step drives the seek may overlap (completion before seek complete) | D | TR 1-188; S1410A 4.10 p.84 |
| 0Ch | Initialize Drive Characteristics | 0 | PIO out, 8 bytes (2.7) | 00h | Byte 1 bit 5 selects the drive: the BIOS sends it twice, for drive 0 and drive 1 | D | TR 1-189 [PDF 201]; LST A-95/96 l.928-944 |
| 0Dh | Read ECC Burst Error Length | 0 | PIO in, 1 byte | 00h | Burst length of the last correctable error; valid only after type 1 code 8 | D | TR 1-189; S1410 4.5.16 p.28 [PDF 31]; LST A-101 l.1332-1353 |
| 0Eh | Read Data from Sector Buffer | 0 | DMA to host, 512 bytes | 03h | BIOS forces block count 1 | D | TR 1-189; LST A-98 l.1079-1083 |
| 0Fh | Write Data to Sector Buffer | 0 | DMA from host, 512 bytes | 03h | BIOS forces block count 1; "recommended practice before formatting" | D | TR 1-189; LST A-98 l.1090-1094; LST A-84 l.43-44 |
| E0h | RAM Diagnostic | 0 | none | 02h | Pattern test of the sector buffer; error type 3 code 0 | D | TR 1-189; S1410 4.5.17 |
| E1h, E2h | Reserved | - | - | - | Invalid command | D | TR 1-189 |
| E3h | Drive Diagnostic | 1, 5 | none | 02h | Recalibrate, seek every track, verify the first ID field of each track; no writes; BIOS time-out uses table byte 0Bh | D | TR 1-190 [PDF 202]; S1410 4.5.20 p.29, 4.7 p.31; LST A-103 l.1508-1510 |
| E4h | Controller Internal Diagnostics | 0 | none | 02h | Processor, buffer, ECC and program checksum self-test; no drive access | D | TR 1-190; S1410 4.5.21 p.29 [PDF 32] |
| E5h | Read Long | 1-5 | DMA to host, count x 516 | 03h | Each sector plus 4 ECC bytes, no correction | D | TR 1-190; S1410 4.5.22; LST A-97 l.1039-1045 |
| E6h | Write Long | 1-5 | DMA from host, count x 516 | 03h | Host supplies the 4 ECC bytes | D | TR 1-190; S1410 4.5.23 p.30 [PDF 33] |
| other | - | - | - | - | Invalid command, type 2 code 0 | D | TR 1-184 [PDF 196] |

Opcode differences to keep in mind: the S1410A firmware uses 0Fh = Write
Sector Buffer, 10h = Read Sector Buffer, 09h = Read Verify, 0Eh = Format
Alternate Track (S1410A contents p.iii [PDF 4]). The IBM adapter uses
0Eh = Read Buffer, 0Fh = Write Buffer and leaves 09h reserved (TR 1-188/189).
The IBM numbering is the one to implement.

### 2.6 Request Sense Status: four sense bytes

| Byte | Bits | Content | Tag | Source |
|---|---|---|---|---|
| 0 | 7 | Address valid: 1 only when the previous command carried a disk address | D | TR 1-181/1-182 [PDF 193-194]; S1410 4.5.6 p.21 |
| 0 | 6 | 0 | D | TR 1-182 |
| 0 | 5-4 | Error type | D | TR 1-182 |
| 0 | 3-0 | Error code | D | TR 1-182 |
| 1 | 7-6 | 0 | D | TR 1-181 |
| 1 | 5 | Drive | D | TR 1-181 |
| 1 | 4-0 | Head | D | TR 1-181 |
| 2 | 7-6 / 5-0 | Cylinder bits 9-8 / sector | D (TR figure), conflicting comment | TR 1-181 shows "Cylinder High, Sector Number" in DCB layout; LST A-99/100 l.1228-1230 comments "BITS 7-5 CYLINDER HIGH, BITS 4-0 SECTOR" (Q7) |
| 3 | 7-0 | Cylinder bits 7-0 | D | TR 1-181 |

Address returned: on a multi-sector error, the failing sector; after a format
or verify command without error, one sector beyond the last track processed;
with error, the track in error. **D** for S1410 (4.5.6 p.21), **I** for IBM.

### 2.7 Error types and codes (sense byte 0, bits 5-0)

From TR 1-182..1-184 [PDF 194-196], with S1410 Tables 4-6..4-8
p.22-23 [PDF 25-26] where TR is identical. The last column is the INT 13h
status the 1982 BIOS returns (LST A-100 l.1294-1306, A-85 l.97-110).

| Code | Meaning | Tag | BIOS AH |
|---|---|---|---|
| 00h | No error | D | 00h |
| 01h | No index signal from drive | D | 20h |
| 02h | No seek complete after a seek (non-buffered step) | D | 40h |
| 03h | Write fault | D | 20h |
| 04h | Drive not ready after select | D | 80h |
| 05h | Not used | D | 00h |
| 06h | Track 0 not found after maximum steps | D | 20h |
| 07h | Not used | D | 00h |
| 08h | Drive still seeking (Test Drive Ready after an overlapped seek; no controller time-out) | D | 40h |
| 10h | ID read error (ECC error in ID field) | D | 10h |
| 11h | Uncorrectable data ECC error | D | 10h |
| 12h | Address mark not found | D | 02h |
| 13h | Not used | D | 00h |
| 14h | Sector not found (cylinder and head correct) | D | 04h |
| 15h | Seek error (cylinder or head did not compare) | D | 40h |
| 16h, 17h | Not used | D | 00h |
| 18h | Correctable data error (data was corrected) | D | 11h, AL = burst length via 0Dh |
| 19h | Bad track flag detected, no retries | D | 0Bh |
| 1Ah | Format error during check track (S1410 only; absent from TR) | D (S1410), U (IBM) | BBh (undefined) |
| 20h | Invalid command | D | 01h |
| 21h | Illegal disk address (beyond maximum) | D | 02h (sic: the 1982 table maps it to "address mark not found") |
| 30h | RAM error in buffer diagnostic | D | 20h |
| 31h | Program memory checksum error | D | 20h |
| 32h | ECC polynomial error | D | 10h |

Codes not in this table make the BIOS return BBh ("undefined error"); a sense
command that itself fails returns FFh (LST A-100 l.1271-1272, A-101
l.1375-1377).

### 2.8 Initialize Drive Characteristics (0Ch): eight parameter bytes

Sent after the DCB, each byte after REQ, most significant byte first
(TR 1-189 [PDF 201]; S1410 4.5.15 p.27-28 [PDF 30-31]; LST A-96/97
l.964-1000 sends table bytes in the order 1, 0, 2, 4, 3, 6, 5, 7):

| Byte | Content | Tag |
|---|---|---|
| 0-1 | Maximum number of cylinders (count, 1-relative), MSB first | D |
| 2 | Maximum number of heads (count, 1-relative), S1410 bits 3-0 | D |
| 3-4 | Starting reduced write current cylinder, MSB first | D |
| 5-6 | Starting write precompensation cylinder, MSB first | D |
| 7 | Maximum ECC data burst length, S1410 bits 3-0 (BIOS tables use 0Bh = 11) | D |

The parameters apply to the drive in DCB byte 1 bit 5. **U** for IBM: whether
the IBM adapter keeps separate parameter sets per drive (the BIOS sends both,
LST A-96 l.930-941) or, like the S1410, requires both drives to be identical
(S1410 4.5.15). Specification: keep one set per drive (it satisfies both).
Reduced write current, precompensation and ECC burst length have no effect on
an image-backed model; they must be stored and accepted. The cylinder and
head counts define the legal address range (illegal address, code 21h) and
multi-sector head/cylinder roll-over.

The 1982 BIOS parameter table (LST A-94 l.826-841 layout; A-95/96 l.874-926
values), 16 bytes per entry: cylinders (word), heads, RWC (word),
precomp (word), ECC burst, control byte, standard time-out, format time-out,
check-drive time-out, 4 reserved.

| Entry (switches) | Cyl | Heads | RWC | WPC | ECC | Control | Time-outs | Capacity at 17 x 512 |
|---|---|---|---|---|---|---|---|---|
| 0 (ON/ON) | 306 | 2 | 306 | 0 | 0Bh | 00h (3 ms) | 0Ch, B4h, 28h | 5.3 MB |
| 1 (ON/OFF) | 375 | 8 | 375 | 0 | 0Bh | 05h (70 us) | 0Ch, B4h, 28h | 26.1 MB |
| 2 (OFF/ON) | 306 | 6 | 128 | 256 | 0Bh | 05h | 0Ch, B4h, 28h | 16.0 MB |
| 3 (OFF/OFF) | 306 | 4 | 306 | 0 | 0Bh | 05h | 0Ch, B4h, 28h | 10.7 MB |

The 62X0822 table contents are **U** (Q3).

INT 13h AH=08h reports cylinders - 2 as the maximum cylinder ("ADJUST FOR 0-N
AND RESERVE LAST TRACK"), heads - 1, and a fixed 17 sectors per track
(LST A-94 l.792-803). TR 1-179 [PDF 191]: "The last cylinder on the fixed
disk drive is reserved for diagnostic use. Diagnostic write tests will destroy
any data on this cylinder." **D**.

### 2.9 Sector buffer, ECC and diagnostics

- **Sector buffer** **D**: stages transfers between disk and host to prevent
  overruns (S1410 1.3.6 p.2 [PDF 6]; TR block diagram 1-180 [PDF 192]).
  Size: one 512-byte sector for the buffer commands (BIOS block count 1,
  LST A-98 l.1081, l.1092); Read/Write Long need 516 bytes per sector
  (TR 1-190). Whether the adapter holds more than one sector: **U**.
- **Write buffer before format** **I**: the BIOS documents AH=0Fh as
  "recommended practice before formatting" (LST A-84 l.43-44), and POST fills
  the buffer from the option ROM at C800:0000 (LST A-87/88 l.304-309).
  Whether IBM format commands write the buffer contents or a fixed 6Ch fill
  into data fields is **U** (S1410 writes 6Ch, 4.5.7 p.23-24; S1410A writes
  6Ch unless DCB byte 5 bit 5 asks for the buffer, 4.5.3.16 p.67 [PDF 74]).
  Q8.
- **ECC** **D**: 32-bit ECC with automatic correction of bursts up to 11 bits
  (TR 1-179 [PDF 191]); maximum correctable burst set by Initialize Drive
  Characteristics (S1410 4.5.15). Typical correction time about 50 ms, more
  than one revolution, hence the re-read option (S1410 4.8 p.31 [PDF 34]).
  For an image-backed model no ECC error ever occurs unless injected;
  Read/Write Long must still transfer 516 bytes per sector. The 4 ECC bytes
  returned by Read Long: the polynomial is not documented in any source (U,
  Q9). Specification: return 4 bytes from a documented deterministic
  function of the data and accept any 4 bytes on Write Long; a later Read of
  that sector returns no error (no correction modelled).
- **Retries** **D**: four retries per sector, reset to four after each good
  sector (TR 1-186; S1410 4.8 p.32 [PDF 35]). S1410A details: three re-reads,
  then recalibrate, seek, one more try (S1410A 4.5.1 p.37 [PDF 44]).
- **Diagnostics order** **D**: internal diagnostics (E4h), RAM diagnostic
  (E0h), Initialize Drive Characteristics, Test Drive Ready until ready, Drive
  Diagnostic (E3h) (S1410 4.7 p.31 [PDF 34]). The 1982 POST runs E0h then E4h
  then the ready/recalibrate/initialize sequence (LST A-87 l.259-302).

### 2.10 Interleave and format

- Interleave 1-16 for 512-byte sectors (TR 1-187/1-188). "Every n-th
  physical sector is the next logical sector"; the controller has to wait a
  full revolution if the host has not drained the buffer in the n-1 sector
  times available (S1410 4.10 p.33 [PDF 36]; S1410A 4.11 p.85 [PDF 92]).
  **D**.
- Sector format on the disk (gaps, sync, ID with cylinder, head, sector, flag
  byte and 4-byte ID ECC; data field with 4-byte ECC) **D** for S1410
  (Table 4-9 and Fig. 4-6, p.30-31 [PDF 33-34]); same for IBM **U**. An
  image-backed model does not store ID fields; the format only matters for
  timing (section 5) and for bad-track flags.
- Bad-track handling: the controller does not remap; Format Bad Track writes
  the flag and later accesses return code 19h; alternate assignment is the
  host's job (S1410 4.9 p.32-33 [PDF 35-36]) **D**.
- Format Drive covers from the DCB address to the last cylinder (S1410 4.5.7)
  **D**; IBM BIOS issues it with AH=07h and the sector field cleared
  (LST A-93 l.754-762).

## 3. Disk model

### 3.1 Geometry

| Drive | Cylinders | Heads | Sectors/track | Bytes | Tag | Source |
|---|---|---|---|---|---|---|
| IBM 10MB / Seagate ST-412 | 306 | 4 | 17 x 512 | 10 653 696 | D | TR 1-195 [PDF 207]; OA1 10MB module p.1 [PDF 321]; ST412 1.2.4 p.3 [PDF 8] (32 x 256 per track in Seagate's own format) |
| IBM 20MB (Type 13 module, 17 Mar 1986) | 306 | 8 | 17 x 512 | 21 307 392 | D | OA1 20MB module, specifications p.9 [PDF 347] (2448 tracks, 21.3 MB, 512 bytes, 17 sectors) |
| Amstrad HD10 (Xebec Owl, SASI) | 306 | 4 | 512-byte selectable | about 10 MB | D (secondary source) | not IBM-compatible hardware |
| Amstrad HD20 (Xebec 171663/X, Tandon 171663/T) | U | U | U | about 20 MB | U | Q2 |

For the IBM-compatible model with the 62X0822 ROM, the supported geometries
are exactly the four entries of that ROM's table (Q3). Until they are read
back on the core (section 9), phase 2 supports at least 306/4/17 (entry 3 in
1982) and leaves the 20 MB geometry as the second target.

### 3.2 Image mapping

**I** (no source defines an image format; this is a design decision that is
consistent with the documented addressing):

- A raw image is the sequence of sectors in cylinder-major order:
  `lba = (cylinder * heads + head) * 17 + sector`, with `sector` 0-based as in
  the DCB (LST A-92 l.662); byte offset `lba * 512`.
- `heads` is the value from Initialize Drive Characteristics for that drive,
  checked against the image size reported by the core (`media_sectors`).
- The image includes the reserved diagnostic cylinder (cylinders - 1).
  A 306/4/17 image is 20 808 sectors (10 653 696 bytes).
- An address with head >= heads, sector >= 17 or cylinder >= cylinders gives
  type 2 code 1 (illegal disk address); an address inside the geometry but
  beyond `media_sectors` gives type 1 code 4 (sector not found) (I).
- Bad-track flags and ID fields cannot be held in a raw image. Phase 2:
  Format Bad Track formats the track and records nothing persistent; reading
  it later succeeds (deviation, to be listed as `fidelity`). Q10.
- Format commands write the fill pattern (Q8) to every sector of the formatted
  track(s).

### 3.3 Step and seek timing

| Item | Value | Tag | Source |
|---|---|---|---|
| Step pulse rates offered | 3 ms, 200 us, 70 us per step (control byte bits 2-0) | D | TR 1-186 |
| Rate used by the 1982 BIOS for its 10 MB entry | 70 us buffered step | D | LST A-95/96 (control 05h) |
| ST-412 track-to-track | 3 ms | D | ST412 1.2.3 p.3 [PDF 8] |
| ST-412 average access | 85 ms with buffered (burst) step, including settling | D | ST412 1.2.3 |
| ST-412 maximum access | 205 ms | D | ST412 1.2.3 |
| ST-412 settling | 15 ms | D | ST412 1.2.3 |
| ST-506 slow seek | head follows pulses, minimum 3.0 ms between steps; seek complete returns about 18 ms typical after the last step | D | ST506 9.1 p.16 [PDF 23] |
| IBM 10MB drive | 3 ms track-to-track, 8.33 ms average latency, 3600 rpm, 5.0 Mbit/s MFM | D | TR 1-196 [PDF 208] |
| IBM 20MB drive (Type 13) | slow seek 3 ms minimum between steps; buffered steps every 70-200 us, burst ends 200 us after the last pulse; seek complete within 100 ms of the last step; access 20 ms track-to-track (average), 85 ms average (1/3 traverse), 200 ms maximum; 8.33 ms latency | D | OA1 20MB module p.4-5 [PDF 342-343], p.9 [PDF 347] |
| Rotation | 3600 rpm, 16.67 ms per revolution, 8.33 ms average latency | D | TR 1-196; ST412 1.2.3-1.2.4 |
| Controller seek time-out | U for IBM; the S1410A measures none for overlapped seeks | D (S1410A) | S1410A 4.10 |

### 3.4 Missing drive

**I**, from the documented error codes and the BIOS flow:

- With no media on a drive, Test Drive Ready, Recalibrate, Seek, Read, Write,
  Verify, Format and Drive Diagnostic complete with the error bit and sense
  type 0 code 4 (drive not ready) (TR 1-182). The BIOS maps this to 80h.
- Initialize Drive Characteristics, the buffer commands, RAM and controller
  diagnostics do not touch the drive and succeed for a missing drive. This is
  required: the BIOS initializes drive 1 on every reset even when only one
  drive exists (LST A-96 l.937-941), and DISK_RESET reports failure if that
  command fails.
- At POST the BIOS counts drive 81h only if reset, recalibrate and initialize
  succeed; a failing recalibrate is retried until a timer limit. Because the
  status low nibble does not read 0Fh with the card in the system unit, the
  limit is about 26 timer ticks (about 1.4 s) on a cold boot (LST A-88
  l.313-348). A missing drive must fail recalibrate promptly (not hang).
- No drive 0 gives a "1701" POST message after up to 25 s of Test Drive Ready
  retries (LST A-87 l.272-291, A-88 l.352-374). **D**.

## 4. Interface to the cores (port list only)

The new module keeps the port list of the current PC1512 adapter so that the
PC1512 (`pc1512_xt_devices`) and PC1640 (`pc1640_core`) instantiations do not
change:

- Clock/reset: `clk`, `reset`.
- I/O request/response: `io_valid`, `io_ready`, `io_write`,
  `io_address[1:0]`, `io_wdata[7:0]`; `io_rsp_valid`, `io_rsp_ready`,
  `io_rdata[7:0]`. Address decode (320h-323h) stays in the core.
- DMA request/response for channel 3: `dma_valid`, `dma_ready`, `dma_write`,
  `dma_wdata[7:0]`, `dma_rsp_valid`, `dma_rsp_ready`, `dma_rdata[7:0]`,
  `dma_tc`, `dma_eop_n`; outputs `drq3`, `irq5`.
- Media: `media_present`, `write_protected`, `media_sectors[31:0]`,
  `drive_type[1:0]`; sector-buffer style backend `media_valid`,
  `media_ready`, `media_write`, `media_lba[31:0]`, `media_offset[8:0]`,
  `media_wdata[7:0]`, `media_rsp_valid`, `media_rsp_ready`,
  `media_rdata[7:0]`, `media_error[2:0]`; `media_fault`.
- Probes: `status_probe[7:0]`, `command_probe[7:0]`, `seek_event`.
- Parameters: `COMMAND_CLOCKS`, `MEDIA_TIMEOUT_CLOCKS`.

The meaning of each signal beyond its name is defined by the consumers and by
phase 2, not copied from the existing body. `write_protected` has no IBM
counterpart (Q11): a write to a protected image should complete with write
fault (type 0 code 3).

## 5. Timing

| Item | Value | Tag | Source / reasoning |
|---|---|---|---|
| SASI phase change to REQ (command phase) | within 10 us | D (S1410) | S1410 4.3.2 p.17 [PDF 20] |
| SASI byte cycle to host | 1.2 us typical, 1.7 us maximum from ACK to next REQ | D (S1410) | S1410 Fig. 4-3 p.17 |
| SASI byte cycle from host | 250-500 ns from ACK to REQ release | D (S1410) | S1410 Fig. 4-4 p.18 [PDF 21] |
| Six DCB bytes accepted back-to-back by port writes | at CPU OUT rate | I | LST A-99 l.1196-1202 |
| REQ quiet after the sixth DCB byte | longer than the host's next status read (about 10-20 us); spec default 100 us, parameter | I | LST A-99 l.1204-1209 |
| Disk data rate | 5.0 Mbit/s MFM: 512 data bytes in about 0.82 ms | D (rate), I (per sector) | TR 1-196; ST412 1.2.3 |
| Sector period | 16.67 ms / 17 = 0.98 ms | I | 3600 rpm (TR 1-196), 17 sectors (TR 1-195) |
| Rotational latency | 0-16.67 ms, average 8.33 ms | D | TR 1-196 |
| Seek | section 3.3 | D | - |
| Command overhead of the IBM adapter firmware | not documented | U | Q12 |
| ECC correction | about 50 ms | D (S1410) | S1410 4.8 p.31 |
| Reset to ready | must be within the BIOS 256-poll loop (I/O bit 0) | I | LST A-89 l.381-390 |
| BIOS time-outs | standard 0Ch, format drive B4h, check drive 28h outer loops of 65 536 polls of 321h | D (counts), I (seconds) | LST A-103 l.1499-1525; at 8 MHz each outer loop is on the order of 1 s |

Phase-2 timing model (recommendation, I): an "instant" mode (all delays a
few clocks except the REQ-quiet minimum) for regression, and a "period" mode
with seek = steps x step rate + settle, latency from a free-running index
counter at 3600 rpm, 0.98 ms per sector and interleave from the last Format
Track of each track (default interleave as chosen by the format command, Q13).

## 6. Coverage needed by the PC1512/PC1640

| Use | Commands and features exercised | Source of the claim | Required in phase 2 |
|---|---|---|---|
| Option ROM POST (1982 listing; 62X0822 assumed similar, Q3) | Reset (321h), E0h, E4h, Test Drive Ready loop, Recalibrate, Initialize Drive Characteristics x 2, Write Sector Buffer (0Fh) by DMA from C800:0000, then drive 81h reset/recalibrate/initialize | LST A-87/88 l.252-348 | yes |
| Status nibble "in system unit" test | 321h low nibble must not read 0Fh with no command | LST A-88 l.316-321 | yes |
| INT 19h boot | Reset, Read (08h) of CHS 0/0/1 to 0000:7C00, 55AAh check | LST A-89/90 l.419-509 | yes |
| INT 13h AH=00/0Dh reset | Port reset, then Initialize Drive Characteristics for both drives | LST A-93 l.688-698 | yes |
| AH=01h status | none (BIOS-internal) | LST A-93 l.705-709 | - |
| AH=02h/03h read/write | Read 08h / Write 0Ah, DMA, IRQ; Request Sense 03h after errors; 0Dh after code 18h | LST A-93, A-99..A-101 | yes |
| AH=04h verify | Ready Verify 05h | LST A-93 l.735-737 | yes |
| AH=05h/06h/07h format | 06h / 07h / 04h | LST A-93 l.744-762 | yes (06h, 04h); 07h accepted (Q10) |
| AH=08h parameters | switches 322h, BIOS table | LST A-94 l.769-818 | yes (322h) |
| AH=09h init | 0Ch x 2 | LST A-95..A-97 | yes |
| AH=0Ah/0Bh long | E5h / E6h, 516-byte DMA | LST A-97 | yes |
| AH=0Ch seek | 0Bh | LST A-97 l.1070-1072 | yes |
| AH=0Eh/0Fh buffer | 0Eh / 0Fh | LST A-98 | yes |
| AH=10h-14h | 00h, 01h, E0h, E3h, E4h | LST A-98 | yes |
| DOS FDISK | INT 13h AH=08h, 00h, 02h, 03h (partition table read/write) | I (not documented in the sources) | covered by the above |
| DOS FORMAT C: | INT 13h AH=08h, 02h, 03h, 04h (surface verify) | I (not documented in the sources) | covered |
| Low-level format / IBM diagnostics | AH=07h, 05h, 0Fh, 12h-14h, 0Ah/0Bh | I (from BIOS function list) | covered; diagnostics need E3h over the whole disk |

The 62X0822 command trace must replace the "assumed similar" rows (Q3).

## 7. Reset, idle and error rules (summary for implementation)

1. Idle: status 00h (bits 3-0 = 0), IRQ = 0, DRQ = 0.
2. Write 322h in idle: BUSY = 1, then command phase (status 0Dh).
3. Six writes to 320h fill the DCB; REQ stays 0 for at least the REQ-quiet
   time; decode the command.
4. Invalid opcode: no data phase, completion byte with error bit, sense type 2
   code 0.
5. Write 321h at any time: abort, return to idle, mask = 0.
6. Completion byte: bit 1 error, bit 5 drive; IRQ5 and bit 5 if mask bit 1.
   Reading it ends BUSY.
7. Sense data refers to the last command and is reported once (S1410 4.5.6:
   "immediately after it detects an error"). After Request Sense, clear it (I).
8. DMA: DRQ3 only with mask bit 0; one byte per DACK cycle; `dma_tc` ends the
   host side early (I: the BIOS never relies on it, the controller counts
   bytes from the block count).

## 8. What is not covered by this specification

- The Amstrad HD10/HD20 SASI host adapter (FAB 104277) and its ROM: different
  hardware (PH), out of scope.
- Electrical timing of the ISA bus (handled by the cores).
- MFM encoding, data separator, write precompensation, reduced write current:
  not observable through an image-backed model.

## 9. Open questions and how to settle them without emulators

Method A: black-box runs of the real 62X0822 option ROM on our own core
(simulation with an instrumented bus monitor, or the board with
`status_probe`/`command_probe` captured), logging every 320h-323h access,
DCB, DMA count and the time between accesses. The ROM is executed, not
disassembled. Method B: measurements on real IBM/Xebec-compatible hardware
(logic analyser on the ISA slot of an XT with an IBM adapter), if the owner
obtains one.

| # | Question | Why it matters | Settle with |
|---|---|---|---|
| Q1 | Bit 2 (C/D) value in data and status phases (inferred 0 and 1); exact status values the 62X0822 ROM compares against | Wrong polarity hangs or fails the ROM | A: log the ROM's `IN 321h` values and the branch it takes; a build option can flip bit 2 in non-command phases to compare |
| Q2 | Geometry of the Amstrad HD20 variants | 20 MB images for the PC1512 | Amstrad service documentation, drive labels, or a real HD20 |
| Q3 | 62X0822 parameter table and command set differences from the 1982 ROM | Supported geometries; commands to implement | A: for each `drive_type` value run INT 13h AH=08h and record CH/CL/DH; log all DCB opcodes during POST, boot, FDISK, FORMAT, IBM diagnostics |
| Q4 | Upper nibble of port 322h; how the IBM card wires the switches | Software that reads the full byte | B; meanwhile FFh-upper is a guess, A shows whether the ROM masks it |
| Q5 | Whether status bit 5 and IRQ5 clear on the completion-byte read, on the mask write, or both | ROM polling and spurious interrupts | A: implement both, log which one the ROM performs first; B for the real card |
| Q6 | Block count 0 | Software passing AL = 0 | B; A shows whether the ROM ever sends it |
| Q7 | Sense byte 2 split (7-6 / 5-0 vs 7-5 / 4-0) | Correct error address for diagnostics | A: force an error at a known CHS and read the sense bytes through the ROM's error reporting (IBM diagnostics display) |
| Q8 | Data-field fill after a format: buffer contents or 6Ch | Contents of freshly formatted sectors | B: format a track, Read Long it; A cannot settle it |
| Q9 | ECC polynomial and Read Long ECC bytes | Diagnostics that check Write Long/Read Long ECC | B, or a Xebec/IBM document not yet found |
| Q10 | Persisting bad-track flags with raw images | Fidelity of Format Bad Track | Design decision for phase 2 (side table or none) |
| Q11 | Write-protected image behaviour | No IBM equivalent | Design decision: write fault (type 0 code 3) |
| Q12 | Firmware overhead per command and per sector of the IBM adapter | Period-accurate speed | B (timestamps on the ISA bus) |
| Q13 | Default interleave used by IBM/DOS tools for the XT disk | Period mode performance | A: log DCB byte 4 of the format command issued by IBM diagnostics/the ROM's format routine |
| Q14 | Whether the adapter keeps separate parameters per drive or requires identical drives | Two-drive configurations | B; phase 2 keeps separate sets |
| Q15 | Self-test or delay after reset on the IBM adapter | Reset timing | B |
| Q16 | Behaviour on 324h-32Fh | Multi-card BIOS paths | B; phase 2 does not respond |

## 10. Provenance of this document

Written from the sources in section 0 only. The current controller RTL and
test bodies, emulator sources, other cores and generated FPGA records about
this controller were not opened. Of the existing PC1512 adapter only its port
list and the instantiation lines of the consumers were read.

## 11. Phase 2 implementation: `palim_xt_fixed_disk`

Added 2026-12-12. The module `rtl/palim_xt_fixed_disk.sv` implements this
specification. Its bench `sim/fixed_disk_tb.sv` and runner
`tools/run_fixed_disk_bench.py` were written from this document only. Neither
the RTL nor the test of the earlier emulator-derived controller, nor any
emulator, was opened.

The name says what the card is (IBM's own generic term is "Fixed Disk
Adapter") without a brand. Since 19 December 2026 it is the only controller
in the repository. Its bench now runs through `tools/run_tests.py`.

### 11.1 Ports and parameters

The port list is the one in section 4, so the PC1512 and PC1640 cores only
change the module name. `dma_tc` and `dma_eop_n` are accepted and unused
(rule 8). `media_fault` is a sticky flag, set when the back end does not
answer within `MEDIA_TIMEOUT_CLOCKS`, cleared by `reset`. `status_probe` is
the value of 321h; `command_probe` the opcode of the current or last DCB;
`seek_event` a one-clock pulse when the cylinder changes.

Input `fast` (added 2026-12-14) is the run-time form of `TIMING_MODE` 0: with
1, seeks, head settling, rotational latency, sector times and the command
overhead take no time; results, sense bytes, status phases, IRQ and DMA
requests are unchanged, and `seek_event` still pulses once per cylinder
change. The REQ quiet time and the back-end limit are kept. With 0 the module
is the period model; with `TIMING_MODE` 0 the input has no effect. A core
without such an option ties it to 0.

| Parameter | Default | Meaning |
|---|---|---|
| `COMMAND_CLOCKS` | 12000 | controller overhead per command, period mode only (Q12) |
| `MEDIA_TIMEOUT_CLOCKS` | 262144 | back-end response limit |
| `CLOCK_HZ` | 48 000 000 | clock, for the period-mode constants |
| `TIMING_MODE` | 1 | 0 instantaneous, 1 period (section 5) |
| `REQ_QUIET_CLOCKS` | 4800 | REQ/DRQ/IRQ quiet after DCB byte 6 (100 us at 48 MHz) |
| `CD_DATA_BIT` | 0 | bit 2 in the data phases; the status phase reads its inverse (Q1) |
| `DEFAULT_INTERLEAVE` | 3 | interleave assumed before any format (Q13; WD 5.8 documents 3:1 for 17 sectors) |
| `FORMAT_FROM_BUFFER` | 0 | format data from `FORMAT_FILL` (6Ch, S1410) or from the sector buffer (Q8) |

### 11.2 Decisions on open questions

| # | Decision |
|---|---|
| Q1 | `CD_DATA_BIT=0`: data phases 09h/0Bh, status 0Fh, command 0Dh. Between phases, and during the REQ quiet time, the low nibble reads 0Ch (busy, C/D=1, no REQ). |
| Q4 | 322h upper nibble reads Fh; drive 1 index 3. |
| Q5 | IRQ5 and bit 5 are `mask bit 1 AND status phase`: both clear on the completion read and on a mask write with bit 1 = 0. |
| Q6 | Block count 0 = 256 sectors (WD1002S-WX2 manual section 5, "a block count of zero equals 256 sectors"). |
| Q7 | Sense byte 2 = cylinder bits 9-8 in bits 7-6, sector in bits 5-0 (TR figure). |
| Q8 | Format fills with 6Ch (S1410); parameter for the buffer. |
| Q9 | Read Long returns four check bytes: byte k = XOR of the data bytes at offsets i with i mod 4 = k. Write Long discards them. |
| Q10 | Format Bad Track formats the track; no flag is kept (fidelity deviation). |
| Q11 | A protected image fails writes and formats with type 0 code 3, before any data phase. |
| Q12 | `COMMAND_CLOCKS` (period mode). |
| Q13 | One interleave value, set by the last format command (0 or above 16 read as 1, as WD 5.8 does for 0); logical sector s sits in slot (s x n) mod 17, which is a permutation because 17 is prime. |
| Q14 | One parameter set per drive. Reset values 153 cylinders, 4 heads (S1410 4.5.15). Reduced write current, precompensation and ECC burst bytes are accepted and dropped: an image cannot observe them. |
| Q15 | No self-test delay after reset; idle at once. |
| Q16 | Only 320h-323h (decode outside the module). |

### 11.3 Behaviour and deviations

- **Buffer**: one 1024 x 8 block RAM (516 bytes used). Each sector is read
  from the back end into the buffer, then transferred to the host; a write
  fills the buffer from the host, then writes the back end in offset order
  0..511.
- **Data phases by PIO**: in any data phase, port 320h moves the same bytes as
  DMA, so a DMA command issued with mask bit 0 clear can be completed by
  polling REQ.
- **Address checks** before each sector: head, sector or cylinder outside the
  geometry gives 21h; inside the geometry but past `media_sectors` gives 14h.
  The sense address is the failing sector, or the next one after success.
- **Errors from the back end**: a read error gives 11h (uncorrectable data
  error), a write error 03h, a time-out 04h plus `media_fault`.
- **Drive 1** is never ready: drive commands fail with 04h, Initialize Drive
  Characteristics and the buffer and diagnostic commands succeed (3.4).
- **Seek** is not overlapped: completion follows head settling, so Test
  Drive Ready never reports code 08h (S1410A overlapped seek, deviation).
- **Retries and ECC correction** are not modelled; no read ever needs them.
- **Diagnostics**: E0h and E4h succeed without testing anything. E3h walks
  every track from cylinder 0 without data transfer.
- **Period mode**: seek = |delta| x step period (3 ms, 200 us or 70 us from
  the control byte) + 15 ms settle; each sector waits for its slot of a
  free-running 3600 rpm rotation and lasts one sector period (16.67 ms / 17);
  a format starts at the index and writes the 17 slots in one revolution;
  E3h spends one sector period per track plus the seeks. Back-end latency
  adds to these times when it is longer.
- **Reset or time-out during a back-end request**: the request stays
  outstanding and its response is absorbed. No other request is sent before
  that, so a later command never receives a byte of the earlier one.
