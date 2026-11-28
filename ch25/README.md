# Chapter 25 - Multi-Load Assets and Scene Transactions

Each folder is an ACME 0.97 project: from inside it run

    acme --vicelabels build/main.vs src/main.asm

and start `build/*.prg` in VICE (x64sc, PAL).

Folders and files:
- `scene_ferry/`
- `scene_ferry_ed1/`: the first edition's program, kept as printed (only the output path and, where present, the test hook were added) to reproduce the bug the chapter describes.
- `scenes/`
- `scenes_ed1/`: the first edition's program, kept as printed (only the output path and, where present, the test hook were added) to reproduce the bug the chapter describes.

Where a folder has a test build, assemble it with `-DTEST=1` (scripted input instead of the joystick):

    acme -DTEST=1 -f cbm -o build/test.prg src/main.asm

The test build needs the scene files on a disk in drive 8: build scenes/ and write them with
`c1541 disk.d64 -write scenes/build/scenea.prg scenea` (and sceneb). Then `x64sc -8 disk.d64 build/test.prg`.
