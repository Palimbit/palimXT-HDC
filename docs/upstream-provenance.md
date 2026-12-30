# Source provenance

The controller `rtl/palim_xt_fixed_disk.sv`, its bench `sim/fixed_disk_tb.sv`
and its runner `tools/run_tests.py` were written from
[cleanroom-spec.md](cleanroom-spec.md), which in turn was written only from
manufacturer documentation. Section 0 of that specification lists the
sources and the clean-room rule; section 10 records how it was written.
Nothing in the current tree is derived from an emulator or another core.

The repository was first extracted from the author's PC1640 and PC1512 FPGA
projects with an earlier controller adapted from the behavioural hard disk
controller of 86Box (`src/disk/hdc_st506_xt.c`, Fred N. van Kempen and Sarah
Walker, GPL-2.0-or-later). That controller, its test and the GPL-2 license
text kept for them were removed on 19 December 2026. The intake records
([ORIGIN.json](../ORIGIN.json), [HISTORY.json](../HISTORY.json)) and the
manifests in `verification/` keep the paths and hashes of those files; the
removal and the last hash of each removed file are in
`verification/drop-legacy-hdc-20261219.json`. The files themselves remain
only in the Git history of the development repository.

No controller ROM, BIOS or disk image is part of the repository. The option
ROM used in local tests is supplied by the user and is not distributed.
