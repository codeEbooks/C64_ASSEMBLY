# Chapter 18 - Projectiles, Weapons and Combat

Each folder is an ACME 0.97 project: from inside it run

    acme --vicelabels build/main.vs src/main.asm

and start `build/*.prg` in VICE (x64sc, PAL).

Folders and files:
- `crossfire_ed1/`: the first edition's program, kept as printed (only the output path and, where present, the test hook were added) to reproduce the bug the chapter describes.
- `crossfire_lab/`
- `flagscan.py`

Where a folder has a test build, assemble it with `-DTEST=1` (scripted input instead of the joystick):

    acme -DTEST=1 -f cbm -o build/test.prg src/main.asm
