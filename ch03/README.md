# Chapter 3 - Registers, Flags, Addresses

| Folder | Section | What it is |
|---|---|---|
| lab/ | 3.2-3.15 | lab03.prg: every example, run with screen off and IRQ off; VICE traces it |
| register_strip/ | 3.18 | strip.prg, the mini-project |
| stale_flag/ | 3.19 | the strip with LDA between CPX and BNE (never ends) |
| far_branch/ | 3.14 | main.asm fails (branch out of range); fixed.asm inverts the condition |
| m6502.py | - | the independent 6510 model used to check every recorded table |

Build each folder from its root: acme --strict-segments --report build/NAME.report --vicelabels build/NAME.vs src/main.asm
