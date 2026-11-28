# Chapter 10 - files

Each folder is an ACME project: from inside it run

    acme --strict-segments --report build/NAME.report --vicelabels build/NAME.vs src/main.asm

Folders:
- no_msb/
- sprite_arena/
- sprite_dma/

Where a folder has a test build, assemble it with -DTEST=1 (scripted input instead of the joystick).
