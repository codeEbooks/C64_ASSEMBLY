# C64 Assembly — companion repository (second edition)

Every program printed in *C64 Assembly: From the First Byte to a Complete Game* (second edition),
one folder per chapter. Each listing in the book names its file here, with line numbers.

## What you need

- **ACME 0.97**, the cross-assembler used throughout the book.
- **VICE 3.10** (the `x64sc` emulator; `c1541` for disk images).
- Python 3 only for the measuring scripts in `generators/` (optional).

## Build and run

Each project is a folder with `src/main.asm` (chapters 1–2 have their own layout, see their READMEs).
From inside the folder:

    acme --vicelabels build/main.vs src/main.asm
    x64sc build/<name>.prg

The `!to` line at the top of each source names the output file. Many projects also have a **test
build** that replaces the joystick with a script or an autopilot, so a whole session runs unattended:

    acme -DTEST=1 -f cbm -o build/test.prg src/main.asm

The `build/` folders already contain the assembled PRGs and the label files for VICE's monitor
(`ll "build/<name>.vs"`), so you can run everything before installing ACME.

## Layout

| Folder | Contents |
|---|---|
| `ch01` … `ch29` | the programs of each chapter; each has its own README |
| `*_ed1` folders | the first edition's program, kept to reproduce the fault described in the chapter's *Where it breaks* section |
| `generators/` | the scripts that assembled the programs, ran them in VICE and produced the figures and measurements of the book |

| Chapter | Subject |
|---|---|
| 1 | The machine behind the blue screen |
| 2 | Assemble, load, debug |
| 3 | Registers, flags, addresses |
| 4 | Arithmetic, bits, loops |
| 5 | Stack, subroutines, interfaces |
| 6 | Interrupts, raster, frame timing |
| 7 | Pointers, tables, data structures |
| 8 | Modules, state machines, dispatch |
| 9 | Screen memory, characters, display modes |
| 10 | Hardware sprites, animation, collisions |
| 11 | Scrolling, raster splits, moving worlds |
| 12 | Sprite multiplexing, culling, slot schedules |
| 13 | SID voices, waveforms, envelopes, sound services |
| 14 | Music drivers, patterns, tempo |
| 15 | Game loops, input, entity state |
| 16 | Level data, rooms, progression |
| 17 | Enemy behavior and AI |
| 18 | Projectiles, weapons and combat |
| 19 | HUD, score, lives and game flow |
| 20 | Menus, options and persistence |
| 21 | Profiling and frame budgets |
| 22 | Fixed-point and lookup tables |
| 23 | Object pools and spatial partitions |
| 24 | Memory layout, overlays and bank-aware assets |
| 25 | Multi-load assets and scene transactions |
| 26 | Compression and safe decompression |
| 27 | Fastloaders and compatibility boundaries |
| 28 | Cartridges and release qualification |
| 29 | Final Fortress: the complete game |

## The generators

`generators/chNN/gen*.py` are the scripts behind the book's figures and tables: they write the
sources, assemble them, run them in VICE with monitor traces, compare the results with independent
models, and capture screenshots. They were written for the authors' workspace; set `ACME`,
`VICE_BIN` and `C64BOOK_ROOT` (the folder that contains this repository as `repo/` and a `build/`
folder) before running one. They are published so that every number in the book can be checked.

## License

The code in this repository is released under the MIT License (see `LICENSE`).
The text and figures of the book are not covered by this license.

Commodore 64 is a trademark of its respective owner. This project is not affiliated with or
endorsed by any Commodore trademark holder.
