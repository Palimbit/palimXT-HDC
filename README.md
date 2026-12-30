# palimXT-HDC

An XT hard disk controller for FPGA recreations of PC/XT-class computers,
written in SystemVerilog.

**License: [GPL-3.0-or-later](LICENSE).** It is free software, and any core
that includes it has to be distributed with its source under the same terms.

The controller is compatible, at the level software sees, with the fixed disk
adapter of the IBM PC/XT, which was built around a Xebec controller. This
project is not affiliated with or endorsed by IBM or Xebec, and it contains
none of their firmware.

The controller is the module `palim_xt_fixed_disk`
(`rtl/palim_xt_fixed_disk.sv`), a clean-room design written only from
manufacturer documentation, as set out in
[docs/cleanroom-spec.md](docs/cleanroom-spec.md). It implements the read,
write, format and diagnostic commands and can model period seek and rotation
times. It was written for the Amstrad PC1512 and PC1640 cores, which use it,
but nothing in it depends on those machines. This project is not affiliated
with or endorsed by Amstrad.

## Version

0.1.0

The tag `v0.1.0` of this repository marks the commit of this version. Its RTL is
the one of commit `9e52450` of `palimXT-HDC-dev`, the development repository.

## Status

This is a first, experimental release. The module passes its simulation
tests with made-up disk contents. No original BIOS or DOS runs in those tests,
and the controller has not been compared against real hardware.

## How it was made

This component was made with generative AI through agentic development: AI coding
agents did the work under the author's direction.

The tests in this repository are the evidence that it works.

## Experimental, no warranty

Treat this as an experimental project for retrocomputing and learning. It is
not ready for production use and is not meant for commercial, industrial or
safety-related designs.

As the GPL says, it comes with no warranty of any kind. If you use it, you do
so at your own risk, and the author accepts no responsibility for the results.
That matters more than usual here: this component writes to disk images.

## What it does

The module handles the controller's four I/O registers, its
six-byte commands, status and sense bytes, the cylinder/head/sector
arithmetic, and transfers by polling or by DMA channel 3 with interrupt 5.
It has its own sector buffer.

It does not store the disk. On the other side it asks your core for one byte
of one sector at a time, and your core answers from wherever the disk image
lives: an SD card, SDRAM, or a service processor.

An extra output, `seek_event`, pulses whenever the heads would move to another
cylinder. A core can use it to play drive sounds, or leave it unconnected.

## Using it in a core

Compile `rtl/palim_xt_fixed_disk.sv` (the file lists `rtl/all.f` and
`rtl/native.f` name it). It uses a single clock and a synchronous reset. Your
core provides:

- the decoding of the controller's four I/O addresses,
- DMA channel 3 and interrupt 5,
- the disk size in sectors and the drive-type switch setting,
- the storage behind the `media_*` signals,
- the `fast` input, or a constant 0,
- the option ROM, if the machine needs one. No ROM is included.

[docs/interface.md](docs/interface.md) describes the signals, the storage
handshake and what happens on reset and on a storage timeout. Section 11 of
[docs/cleanroom-spec.md](docs/cleanroom-spec.md) lists the parameters, the
`fast` input, the commands and the deviations.

## Testing

You need Python 3.10 or later and Icarus Verilog (tested with version 13).
Development is done on Windows with MSYS2 UCRT64; other platforms should work
but are not tested.

```sh
python tools/run_tests.py --all
python tools/run_tests.py --negatives
python tools/run_tests.py --negative irq-mask
```

The first command runs the bench with instantaneous timing, period timing,
inverted C/D polarity and the `fast` input. The second runs the sixteen
negative controls, each of which breaks one line of the design on purpose and
checks that the bench notices; the third runs one of them. Use
`--iverilog-bin` if `iverilog` and `vvp` are not on your PATH. Results go to
`build/`.

The bench covers the command set, sector reads and writes by polling and by
DMA, multi-sector transfers across heads and cylinders, format and
interleave, sense bytes, interrupt and DMA masking, write protection, a
missing drive, illegal addresses, storage errors and a reset during a
storage request.

## What is and is not covered

- It is compatible with the IBM PC/XT controller. It is **not** the hard disk
  adapter that Amstrad fitted to its own machines.
- It formats by writing a fill byte and returns four stand-in check bytes
  for Read Long; section 11.3 of the specification lists its deviations.
- Only the first drive is backed by storage.
- The signals on the drive cable are not modelled.
- Everything above is simulation. Fitting, timing and testing on a board are
  the job of the core that uses the controller.

## License

Copyright (c) 2026 rtzor (Palimbit).

palimXT-HDC is distributed under the
[GNU General Public License, version 3 or later](LICENSE)
(GPL-3.0-or-later). The controller, its bench and its specification are
clean-room work written from manufacturer documentation; no emulator or other
core was used as a source. [NOTICE.md](NOTICE.md) has the details.

In practice: if you distribute an FPGA core that includes this controller,
the core has to be distributed with its source under compatible terms.

The repository contains no controller ROM, BIOS or disk images.

## Project history and records

Until 19 November 2026 the project was called `palimXEBEC-XT`; it was
renamed before the first release to keep third-party brand names out of the
names. On 19 December 2026 an earlier controller, adapted from an emulator,
was removed, and `palim_xt_fixed_disk` became the only controller.

The project keeps a record of where every file came from:
[ORIGIN.json](ORIGIN.json), [HISTORY.json](HISTORY.json),
[docs/upstream-provenance.md](docs/upstream-provenance.md) and the files in
`verification/`. Records and evidence written before those changes still use
the old names and describe the files of that time; that is intentional. These
commands check the trail:

```sh
python tools/check_release.py
python tools/rename_record.py
```

The trail continues through later maintenance records in `verification/`,
such as `verification/cleanup-20261217.json` and
`verification/drop-legacy-hdc-20261219.json`. These commands verify file
inventories and hashes. They say nothing about whether the controller works.

Development happens in a private repository, `palimXT-HDC-dev`. The repository
`palimXT-HDC` receives the versions that are released.
