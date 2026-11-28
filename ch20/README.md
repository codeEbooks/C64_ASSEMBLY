# Chapter 20 - Menus, Options and Persistence

Each folder is an ACME 0.97 project: from inside it run

    acme --vicelabels build/main.vs src/main.asm

and start `build/*.prg` in VICE (x64sc, PAL).

Folders and files:
- `front_desk/`
- `front_desk_ed1/`: the first edition's program, kept as printed (only the output path and, where present, the test hook were added) to reproduce the bug the chapter describes.

Where a folder has a test build, assemble it with `-DTEST=1` (scripted input instead of the joystick):

    acme -DTEST=1 -f cbm -o build/test.prg src/main.asm

The test builds expect a disk in drive 8. In VICE: `x64sc -8 disk.d64 build/test1.prg`.
-DTEST=1 plays a whole session, -DTEST=2 sets HARD and loads, -DTEST=3 saves the defaults.
