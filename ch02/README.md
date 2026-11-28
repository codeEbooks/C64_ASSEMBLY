# Chapter 2 - Assemble, Load, Debug

Four ACME projects. Build each one from its own folder with `build.bat` (Windows) or `sh build.sh`.

| Folder | Section | Output |
|---|---|---|
| signature/ | 2.4-2.11 | build/chapter02.prg at $C000 (start with SYS 49152) |
| stub/ | 2.13 | build/autorun.prg with a BASIC line, 10 SYS 2064 |
| split/ | 2.14 | build/chapter02.prg, identical bytes to signature/ |
| color_sweep/ | 2.18 | build/sweep.prg, the mini-project |

Each build also writes build/*.report (assembler report) and build/*.vs (labels for the VICE monitor: ll "build/NAME.vs").
