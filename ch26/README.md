# Chapter 26 - Compression and Safe Decompression

Each folder is an ACME 0.97 project: from inside it run

    acme --vicelabels build/main.vs src/main.asm

and start `build/*.prg` in VICE (x64sc, PAL).

Folders and files:
- `rle_forge/`
- `rle_forge_ed1/`: the first edition's program, kept as printed (only the output path and, where present, the test hook were added) to reproduce the bug the chapter describes.

Where a folder has a test build, assemble it with `-DTEST=1` (scripted input instead of the joystick):

    acme -DTEST=1 -f cbm -o build/test.prg src/main.asm

`tools/rle_forge.py` is the packer: it writes `src/rle_assets.inc`. -DTEST=2 decodes eight hostile streams.
