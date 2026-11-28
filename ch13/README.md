# Chapter 13 - SID Voices, Waveforms, Envelopes, Sound Services

Each folder is an ACME 0.97 project: from inside it run

    acme --vicelabels build/main.vs src/main.asm

and start `build/*.prg` in VICE (x64sc, PAL).

Folders and files:
- `audio.py`
- `sid_command_deck/`
- `tones/`

Where a folder has a test build, assemble it with `-DTEST=1` (scripted input instead of the joystick):

    acme -DTEST=1 -f cbm -o build/test.prg src/main.asm
