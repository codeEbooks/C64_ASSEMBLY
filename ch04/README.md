# Chapter 4 - files

Each folder is an ACME project: from inside it run

    acme --strict-segments --report build/NAME.report --vicelabels build/NAME.vs src/main.asm

Folders:
- broken_carry/
- lab/
- score_panel/

Where a folder has a test build, assemble it with -DTEST=1 (scripted input instead of the joystick).
