# Authorship, licenses and references

palimXT-HDC is maintained by rtzor (Palimbit) and distributed under
GPL-3.0-or-later; the full text is in LICENSE.

## The owner's own files

All files in this repository are copyright (c) 2026 rtzor (Palimbit),
GPL-3.0-or-later: the controller `rtl/palim_xt_fixed_disk.sv`, its bench
`sim/fixed_disk_tb.sv`, the specification `docs/cleanroom-spec.md`, the Python
tools, the documentation and the records.

The controller, bench and specification are clean-room work. They were
written only from manufacturer documentation, listed in section 0 of
`docs/cleanroom-spec.md`; no emulator, other FPGA core or existing controller
RTL was opened while writing them.

An earlier controller in this repository was adapted from the 86Box emulator
(GPL-2.0-or-later). It was removed on 19 December 2026 and no part of it
remains; `verification/drop-legacy-hdc-20261219.json` records the removal.

## Names and compatibility

"IBM" and "Xebec" are used only to say what this controller is compatible
with, and "Amstrad" only to name the machines whose cores use it. This
project is not affiliated with or endorsed by any of them. It is not the hard
disk adapter that Amstrad fitted to its own machines.

## Not included

No controller ROM, BIOS, DOS or disk image is distributed. Python and Icarus
Verilog are external tools.

## Records

ORIGIN.json and HISTORY.json keep the extraction from the author's PC1640 and
PC1512 FPGA projects. Later changes are in
verification/maintenance-20261112.json, the rename of the module, files
and project in verification/rename-20261119.json, the release cleanup in
verification/cleanup-20261217.json, and the removal of the earlier controller
in verification/drop-legacy-hdc-20261219.json. Those records describe the
files as they were at the time.
