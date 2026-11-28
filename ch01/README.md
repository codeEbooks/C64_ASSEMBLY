# Chapter 1 - The Machine Behind the Blue Screen

| File | What it is |
|---|---|
| border.asm / border.bin | Listing 1.1, the six-byte routine at $C000 |
| border_loader.bas / .prg | Listing 1.2, BASIC loader (DATA written from border.bin) |
| signature.asm / .bin | Listing 1.4, eleven bytes, two registers |
| signature_loader.bas / .prg | Listing 1.5 |
| broken_loader.bas / .prg | The loader with three faults (Where it breaks, Exercise 1.4) |
| palette.asm / .prg | Draws the sixteen colors (Figure 1.4) |
| meas01.py | Measures the grey level of each color in the screenshot (Table 1.5) |
| monitor_commands.txt | The VICE monitor commands of Listing 1.3 |

Build: `acme -f plain -o border.bin border.asm`, `acme palette.asm`;
BASIC files: `petcat -w2 -o border_loader.prg -- border_loader.bas`.
