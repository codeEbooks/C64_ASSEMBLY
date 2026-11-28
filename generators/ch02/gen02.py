"""Chapter 2: build the four projects, capture diagnostics, monitor logs and figures.

repo/ch02/<project>/src/*.asm  ->  ACME (report + VICE labels)  ->  build/
Every message, report line, label line and figure printed in the chapter is
produced here by the real tools.
"""
import json
import re
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ACME, ED2, acme, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402

REPO = ED2 / "repo" / "ch02"
BUILD = ED2 / "build" / "ch02"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {"acme": "ACME 0.97", "vice": "VICE 3.10"}

STUB = """\
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20       ; token SYS and a space
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0
"""

PROJECTS = {
    "signature": {
        "src/main.asm": """\
!cpu 6510
!to "build/chapter02.prg", cbm

BORDER     = $d020
BACKGROUND = $d021

* = $c000

start:
    lda #$07        ; yellow
    sta BORDER
    lda #$00        ; black
    sta BACKGROUND
    rts
"""},
    "stub": {
        "src/main.asm": """\
!cpu 6510
!to "build/autorun.prg", cbm

BORDER     = $d020
BACKGROUND = $d021

""" + STUB + """
start:
    lda #$07
    sta BORDER
    lda #$00
    sta BACKGROUND
    rts
"""},
    "split": {
        "src/constants.asm": """\
; src/constants.asm - hardware names and palette values
BORDER          = $d020
BACKGROUND      = $d021
COLOR_BLACK     = $00
COLOR_WHITE     = $01
COLOR_RED       = $02
COLOR_CYAN      = $03
COLOR_PURPLE    = $04
COLOR_GREEN     = $05
COLOR_BLUE      = $06
COLOR_YELLOW    = $07
""",
        "src/main.asm": """\
!cpu 6510
!to "build/chapter02.prg", cbm
!source "src/constants.asm"

* = $c000
start:
    lda #COLOR_YELLOW
    sta BORDER
    lda #COLOR_BLACK
    sta BACKGROUND
    rts
"""},
    "color_sweep": {
        "src/constants.asm": """\
; src/constants.asm - color sweep
BORDER           = $d020
BACKGROUND       = $d021
FINAL_BORDER     = $06
FINAL_BACKGROUND = $00
""",
        "src/main.asm": """\
!cpu 6510
!to "build/sweep.prg", cbm
!source "src/constants.asm"

""" + STUB + """
start:
    ldx #$00
color_loop:
    stx BORDER          ; X is the color: 0..15
    jsr delay
    inx
    cpx #$10
    bne color_loop

    lda #FINAL_BORDER
    sta BORDER
    lda #FINAL_BACKGROUND
    sta BACKGROUND
    rts

delay:                  ; keeps X; uses A and Y
    lda #$08
delay_outer:
    ldy #$00
delay_inner:
    dey
    bne delay_inner
    sec
    sbc #$01
    bne delay_outer
    rts
"""},
}

BUILD_BAT = """@echo off
rem Build from the project root: build.bat
if not exist build mkdir build
acme --strict-segments --report build/{n}.report --vicelabels build/{n}.vs src/main.asm
"""
BUILD_SH = """#!/bin/sh
# Build from the project root: sh build.sh
mkdir -p build
acme --strict-segments --report build/{n}.report --vicelabels build/{n}.vs src/main.asm
"""


def build(proj, name):
    d = REPO / proj
    (d / "build").mkdir(exist_ok=True)
    rc, msg = acme("src/main.asm", None, d, ("--strict-segments", "--report", f"build/{name}.report",
                                            "--vicelabels", f"build/{name}.vs"))
    assert rc == 0, (proj, msg)
    return d / "build"


for proj, files in PROJECTS.items():
    d = REPO / proj
    shutil.rmtree(d, ignore_errors=True)
    for f, text in files.items():
        (d / f).parent.mkdir(parents=True, exist_ok=True)
        (d / f).write_text(text, encoding="utf-8", newline="\n")
    name = re.search(r'!to "build/([\w]+)\.prg"', files["src/main.asm"]).group(1)
    (d / "build.bat").write_text(BUILD_BAT.format(n=name), encoding="utf-8", newline="\r\n")
    (d / "build.sh").write_text(BUILD_SH.format(n=name), encoding="utf-8", newline="\n")
    out = build(proj, name)
    prg = (out / f"{name}.prg").read_bytes()
    facts[proj] = {"name": name, "size": len(prg), "load": f"${prg[1]:02X}{prg[0]:02X}",
                   "head": " ".join(f"{b:02X}" for b in prg[:16])}

sig = (REPO / "signature" / "build" / "chapter02.prg").read_bytes()
assert sig == bytes.fromhex("00c0a9078d20d0a9008d21d060"), sig.hex()
split = (REPO / "split" / "build" / "chapter02.prg").read_bytes()
assert split == sig                        # the split changes files, not bytes
facts["split_equals_signature"] = True

# --------------------------------------------------- diagnostics, on purpose
diag = {}
broken_dir = BUILD / "broken"
cases = {
    "mnemonic": ("    sta BORDER", "    sat BORDER"),
    "quote": ('!to "build/chapter02.prg", cbm', '!to "build/chapter02.prg, cbm'),
}
for case, (old, new) in cases.items():
    shutil.rmtree(broken_dir, ignore_errors=True)
    shutil.copytree(REPO / "signature", broken_dir)
    src = broken_dir / "src" / "main.asm"
    src.write_text(src.read_text(encoding="utf-8").replace(old, new, 1), encoding="utf-8")
    prg = broken_dir / "build" / "chapter02.prg"
    before = prg.stat().st_mtime_ns
    rc, msg = acme("src/main.asm", None, broken_dir, ("--strict-segments",))
    diag[case] = {"rc": rc, "msg": msg.replace(str(broken_dir), ""), "old_prg_kept": prg.exists() and
                  prg.stat().st_mtime_ns == before}
# missing build directory
shutil.rmtree(broken_dir, ignore_errors=True)
shutil.copytree(REPO / "signature", broken_dir)
shutil.rmtree(broken_dir / "build")
rc, msg = acme("src/main.asm", None, broken_dir, ("--strict-segments",))
diag["nodir"] = {"rc": rc, "msg": msg}
shutil.rmtree(broken_dir, ignore_errors=True)
facts["diagnostics"] = diag

# ------------------------------------------------------------- VICE: figures
sigb = REPO / "signature" / "build"
run_vice(BUILD / "load_sys.png", cycles=15_000_000, drive8=sigb,
         keybuf='load"chapter02.prg",8,1\nsys 49152\n')
stubb = REPO / "stub" / "build"
run_vice(BUILD / "stub_list_run.png", cycles=15_000_000, drive8=stubb,
         keybuf='load"autorun.prg",8\nlist\nrun\n')

# monitor with labels: entry breakpoint and a watch on $D020, as traces
mon = BUILD / "mon_labels.txt"
vs = (sigb / "chapter02.vs").resolve().as_posix()
mon.write_text(f'll "{vs}"\n'
               'trace exec .start\ncommand 1 "r"\n'
               'trace store d020\ncommand 2 "r"\n'
               'trace store d021\ncommand 3 "r"\n', encoding="ascii")
run_vice(None, cycles=15_000_000, drive8=sigb, keybuf='load"chapter02.prg",8,1\nsys 49152\n',
         moncommands=mon, monlog=BUILD / "mon_labels.log")
log = (BUILD / "mon_labels.log").read_text(encoding="latin-1")
(BUILD / "mon_labels_clean.txt").write_text(log, encoding="utf-8")

# color sweep: stopwatch at every pass through color_loop
csb = REPO / "color_sweep" / "build"
vs2 = (csb / "sweep.vs").resolve().as_posix()
mon2 = BUILD / "mon_sweep.txt"
mon2.write_text(f'll "{vs2}"\ntrace exec .color_loop\ncommand 1 "r"\n', encoding="ascii")
run_vice(None, cycles=20_000_000, drive8=csb, keybuf='load"sweep.prg",8\nrun\n',
         moncommands=mon2, monlog=BUILD / "mon_sweep.log")
slog = (BUILD / "mon_sweep.log").read_text(encoding="latin-1")
regs = re.findall(r"^\.;([0-9a-f]{4}) ([0-9a-f]{2}) ([0-9a-f]{2}) ([0-9a-f]{2}) ([0-9a-f]{2}) .*?(\d+)\s*$",
                  slog, re.M)
hits = [(int(x, 16), int(c)) for pc, a, x, y, sp, c in regs]
assert len(hits) == 16 and [h[0] for h in hits] == list(range(16)), hits
deltas = [hits[i + 1][1] - hits[i][1] for i in range(15)]


def model_iteration():
    """Independent cycle count of one pass, from the 6510 instruction timings."""
    inner = 256 * (2 + 3) - 1                    # DEY, BNE taken 255x, not taken once
    outer = 8 * (2 + inner + 2 + 2 + 3) - 1      # LDY, inner, SEC, SBC, BNE (last not taken)
    delay = 2 + outer + 6                        # LDA #, outer loop, RTS
    return 4 + 6 + delay + 2 + 2 + 3             # STX abs, JSR, delay, INX, CPX #, BNE taken


facts["sweep"] = {"model_cpu_cycles": model_iteration(), "measured": deltas,
                  "min": min(deltas), "max": max(deltas), "first_hit_cycle": hits[0][1]}
# a frame captured in the middle of the sweep: the border shows the color change
mid = hits[6][1] + 3000
facts["sweep"]["mid_cycle"] = mid
run_vice(BUILD / "sweep_mid.png", cycles=mid, drive8=csb, keybuf='load"sweep.prg",8\nrun\n')
run_vice(BUILD / "sweep_end.png", cycles=20_000_000, drive8=csb, keybuf='load"sweep.prg",8\nrun\n')

for n in ("load_sys", "stub_list_run", "sweep_mid", "sweep_end"):
    to_print(BUILD / f"{n}.png", BUILD / f"fig_{n}.png", scale=3, crop=None)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k != "diagnostics"}, indent=1))
for k, v in diag.items():
    print(k, v)
