# Chapter 27 - Fastloaders and Compatibility Boundaries

Each folder is an ACME 0.97 project: from inside it run

    acme --vicelabels build/main.vs src/main.asm

and start `build/*.prg` in VICE (x64sc, PAL).

Folders and files:
- `loader_switchboard/`
- `loader_switchboard_ed1/`: the first edition's program, kept as printed (only the output path and, where present, the test hook were added) to reproduce the bug the chapter describes.
- `payloads/`

Where a folder has a test build, assemble it with `-DTEST=1` (scripted input instead of the joystick):

    acme -DTEST=1 -f cbm -o build/test.prg src/main.asm

The KERNAL backend needs `switcha` and `switchb` (from payloads/) on a disk in drive 8.
