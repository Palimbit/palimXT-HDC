# Contributing to palimXT-HDC

`palim_xt_fixed_disk` is clean-room work, written from manufacturer
documentation ([docs/cleanroom-spec.md](docs/cleanroom-spec.md)). While you
change it, please do not open the sources of an emulator, another core, or an
earlier version of the body of the controller.

It has to stay independent of the machine, of the firmware of the board and of
the storage behind it. The handshakes with the backend, the DMA and IRQ
behaviour, and what happens on a reset or while a transfer drains are explicit
contracts, and a change should leave them just as explicit.

After a change of logic, run the bench with its negative controls:

```sh
python tools/run_tests.py --all --negatives
```

Passing it does not qualify the controller on real hardware. It is not the
original Amstrad SASI adapter either, and should not be described as one.
Names of modules do not carry the brand names of other companies.

All the files are GPL-3.0-or-later. BIOS images, controller ROMs and bytes of
original disk images stay out of the repository.
