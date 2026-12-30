# Controller and virtual disk contract

This document describes how a core connects `palim_xt_fixed_disk`. The
registers, commands, parameters, timing model and deviations are specified in
[cleanroom-spec.md](cleanroom-spec.md): sections 1 and 2 for what software
sees, section 4 for the port list and section 11 for the implementation.

The host supplies one synchronous clock and an active-high synchronous reset,
four predecoded byte I/O addresses (`io_address[1:0]` for 320h-323h), a byte
DMA request/response port for channel 3, and the media back end. Route `drq3`
and `irq5` to DMA channel 3 and interrupt 5. Address decoding and any option
ROM window stay in the core, so a different machine can use its own decoder
without modifying the controller.

## Register interface and handshakes

| Offset | Read | Write |
| --- | --- | --- |
| 0 (320h) | Data, sense bytes or completion byte | Six-byte command block, parameter or data bytes |
| 1 (321h) | Hardware status | Controller reset |
| 2 (322h) | Configuration switches | Controller select |
| 3 (323h) | FFh | Bit 0 DMA enable, bit 1 IRQ enable |

I/O and DMA each have a request valid/ready pair and a response valid/ready
pair. A request is accepted on the clock where valid and ready are both high;
a read answers with one response, held until its ready is high. A request is
not accepted while its own response is pending. When the I/O port and the
DMA port present a request on the same clock, the I/O request is accepted
first. One accepted byte has one effect: a stretched request is not
permission to repeat an accepted transaction.

`dma_tc` and `dma_eop_n` are accepted and not used: the controller counts the
bytes of each block itself (section 7 of the specification, rule 8).

## Drive and media

- `drive_type[1:0]` is the drive-0 index of the configuration switches read
  at 322h (section 1.6). The geometry itself comes from the Initialize Drive
  Characteristics command, as on the original adapter; before that command
  the drive parameters are the power-up values of section 11.2 (Q14).
- `media_sectors` is the image size in 512-byte sectors. An address inside
  the geometry but past the image fails with "sector not found" (section
  11.3).
- `media_present` and `write_protected` are host policy inputs. Only drive 0
  is backed by storage; drive 1 is never ready. A protected image fails
  writes and formats before any data phase (Q11). The back end must still
  enforce its own permissions.

## Media back end

The media port moves one byte per request:

- `media_lba` is `(cylinder * heads + head) * 17 + sector`, zero-based, and
  `media_offset` the byte 0-511 inside that sector. `media_write`
  distinguishes a store from a load. A sector is written in offset order
  0..511.
- There is one outstanding request, no out-of-order completion and no clock
  crossing in this interface. Add a bridge for an asynchronous back end.
- On a write the back end captures `media_wdata` when valid and ready are
  both high. On a read it answers with `media_rsp_valid` and
  `media_rdata`. The controller always accepts a response
  (`media_rsp_ready` is 1).
- A response with `media_error` other than zero marks a failed byte: a read
  error completes the command with an uncorrectable data error, a write
  error with a write fault.
- If no response arrives within `MEDIA_TIMEOUT_CLOCKS` clocks, the command
  fails with "drive not ready" and `media_fault` is set until `reset`.
  A request that was accepted stays outstanding; see below.

## Reset and late responses

`reset` clears the controller state, including `media_fault` and the record of
an outstanding request, so the back end must have no unanswered request when
`reset` ends, or must not accept a new one before it has answered the old one.
A write to 321h aborts any command and returns to idle with the mask register
at 00h.

If a back-end request is outstanding when a command is aborted or times out,
its response is absorbed when it arrives, for reads and for writes, and no new
request is sent before that. A later command therefore never takes the
response of an earlier one. A command that has to wait for that late response
has the full `MEDIA_TIMEOUT_CLOCKS` for it and otherwise fails with "drive not
ready" as well. The disk works again as soon as the response has arrived. If
it never arrives, only `reset` recovers the disk: a write to 321h cannot tell
a lost response from a late one.

Media or image replacement, a changed geometry or write protection must
be coordinated by the host; do not remount a backing file under an
outstanding write.

## Timing

`COMMAND_CLOCKS`, `MEDIA_TIMEOUT_CLOCKS` and `REQ_QUIET_CLOCKS` count clocks.
`CLOCK_HZ` tells the period model the clock frequency, so seek, settle and
rotation times stay correct at another frequency. `TIMING_MODE` 0 or the
`fast` input remove the mechanical delays; see section 11.1 of the
specification.

## Probes

`status_probe` is the value of 321h and `command_probe` the opcode of the
current or last command block. `seek_event` pulses for one clock when the
heads move to another cylinder; a core can drive a sound generator from it
or leave it unconnected. None of them change controller behaviour.

## Tests

`sim/fixed_disk_tb.sv` plays the BIOS sequences of the specification against
a byte-wide image back end and a single-transfer DMA engine, with
deterministic byte patterns held in the bench. Production image ownership,
caching, SD access, ROM upload and durable flush are responsibilities of the
surrounding core. No BIOS or image bytes are in the RTL; a host may
separately map a legally supplied compatible option ROM.
