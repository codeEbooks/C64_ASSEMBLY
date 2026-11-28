"""Chapter 3: the register/flag/addressing lab, the status strip and two failures.

lab03.prg runs the chapter's examples with the screen blanked and interrupts
off, so that VICE's trace of every instruction shows the true register state
and the true cycle count.  The same bytes are then executed by tools/m6502.py,
an independent model written from the datasheet; the script asserts that both
agree before any number reaches the book.
"""
import json
import re
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, acme, run_vice  # noqa: E402
from figures import to_print  # noqa: E402
from m6502 import CPU  # noqa: E402

REPO = ED2 / "repo" / "ch03"
BUILD = ED2 / "build" / "ch03"
for d in (REPO, BUILD):
    d.mkdir(parents=True, exist_ok=True)
facts = {}

STUB = """\
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0
"""

# The lab: every example of the chapter, in order, between .lab and .lab_end.
# Each group starts with a label so that the book can quote it by name.
LAB = STUB + r"""
SCORE   = $c100             ; scratch byte for the store examples
TABLE   = $c000             ; 16 bytes of known data
ROW     = $04f0             ; data straddling the $04ff/$0500 page boundary
PTR     = $fb               ; zero-page pointer pair $fb/$fc
PTR2    = $fd               ; second pair $fd/$fe

start:
    sei                     ; no KERNAL interrupt during the measurement
    lda $d011
    sta saved_d011
    and #%11101111          ; DEN=0: screen blanked, no badlines
    sta $d011
    ldx #2                  ; let two complete frames pass with DEN=0
frame:
-   bit $d011
    bpl -                   ; wait for raster line 256+
-   bit $d011
    bmi -                   ; wait for raster line 0
    dex
    bne frame
    jsr lab
    lda saved_d011
    sta $d011
    cli
    rts

lab:
; ---- known data -------------------------------------------------
    ldx #15
-   txa
    sta TABLE,x
    ora #$a0
    sta ROW,x
    eor #$f0
    sta ROW+16,x
    dex
    bpl -
    lda #<ROW
    sta PTR
    lda #>ROW
    sta PTR+1
    lda #<TABLE
    sta PTR2
    lda #>TABLE
    sta PTR2+1
    lda #$5a
    sta $02                 ; $02 is free; read back by the zero-page wrap
; ---- 3.2 through the accumulator ---------------------------------
ex_acc:
    lda #$05
    clc
    adc #$03
    sta SCORE
; ---- 3.6 zero and negative --------------------------------------
ex_nz:
    lda #$00
    lda #$7f
    lda #$80
    lda #$ff
    sta SCORE
; ---- 3.7 carry and overflow -------------------------------------
ex_cv:
    clc
    lda #$fe
    adc #$05
    clc
    lda #$7f
    adc #$01
    sec
    lda #$05
    sbc #$02
    sec
    lda #$02
    sbc #$05
; ---- 3.8 compare ------------------------------------------------
ex_cmp:
    lda #$27
    cmp #$28
    lda #$28
    cmp #$28
    lda #$29
    cmp #$28
; ---- 3.10 / 3.11 / 3.12 / 3.13 addressing modes ------------------
ex_modes:
    lda #$2a
    lda PTR
    lda TABLE
    sta PTR2                ; zero page store (PTR2 is rebuilt below)
    sta SCORE
    lda #<TABLE
    sta PTR2
    ldx #$04
    lda TABLE,x
    lda $fe,x               ; zero page,X: $fe+4 wraps to $02
    ldy #$0f
    lda ROW,y               ; $04ff, same page
    ldy #$10
    lda ROW,y               ; $0500, page crossed
    sta ROW,y               ; stores never pay the extra cycle
    ldy #$0f
    lda (PTR),y             ; ($fb)=$04f0 +$0f = $04ff
    ldy #$10
    lda (PTR),y             ; +$10 = $0500, page crossed
    ldx #$02
    lda (PTR,x)             ; X selects the pair at $fd: TABLE
; ---- 3.14 / 3.15 branches -----------------------------------------
ex_branch:
    lda #$01
    beq +                   ; not taken
+   lda #$00
    beq +                   ; taken, same page
+   jmp br_cross
    !align 255, 252, $ea    ; put the next branch at $xxfc
br_cross:
    beq br_target           ; taken, next PC $xxfe, target on the next page
    !fill 6, $ea
br_target:
    nop
lab_end:
    rts

saved_d011: !byte 0
"""


def write(rel, text):
    p = REPO / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8", newline="\n")
    return p


def build(proj, extra=()):
    d = REPO / proj
    (d / "build").mkdir(exist_ok=True)
    name = re.search(r'!to "build/(\w+)\.prg"', (d / "src/main.asm").read_text()).group(1)
    rc, msg = acme("src/main.asm", None, d, ("--strict-segments", "--report", f"build/{name}.report",
                                            "--vicelabels", f"build/{name}.vs", *extra))
    return rc, msg, d / "build" / f"{name}.prg", d / "build" / f"{name}.vs"


def labels(vs):
    out = {}
    for l in vs.read_text().splitlines():
        m = re.match(r"al C:([0-9a-f]{4}) \.(\S+)", l)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out


# ================================================================ the lab
shutil.rmtree(REPO / "lab", ignore_errors=True)
write("lab/src/main.asm", '!cpu 6510\n!to "build/lab03.prg", cbm\n' + LAB)
rc, msg, prg, vs = build("lab")
assert rc == 0, msg
L = labels(vs)
mon = BUILD / "mon_lab.txt"
mon.write_text(f'trace exec {L["lab"]:04x} {L["lab_end"]:04x}\n', encoding="ascii")
run_vice(None, cycles=12_000_000, autostart=prg, moncommands=mon, monlog=BUILD / "mon_lab.log")
log = (BUILD / "mon_lab.log").read_text(encoding="latin-1").replace("\r", "")
TR = re.compile(r"^\.C:([0-9a-f]{4})  ((?:[0-9A-F]{2} ?){1,3}) +(\S.*?) +- A:([0-9a-fA-F]{2}) X:([0-9a-fA-F]{2}) "
                r"Y:([0-9a-fA-F]{2}) SP:([0-9a-fA-F]{2}) ([.A-Z-]{8}) +(\d+)$", re.M)
trace = [dict(pc=int(m[1], 16), bytes=m[2].strip(), text=m[3].strip(), a=int(m[4], 16), x=int(m[5], 16),
              y=int(m[6], 16), sp=int(m[7], 16), p=m[8], cyc=int(m[9])) for m in TR.finditer(log)]
trace = [t for t in trace if L["lab"] <= t["pc"] <= L["lab_end"]]
assert trace and trace[0]["pc"] == L["lab"], (len(trace), log[:400])
assert trace[-1]["pc"] == L["lab_end"]

# measured: state *after* instruction i = registers shown before instruction i+1
measured = []
for i in range(len(trace) - 1):
    t, n = trace[i], trace[i + 1]
    measured.append({"pc": t["pc"], "bytes": t["bytes"], "text": t["text"], "a": n["a"], "x": n["x"],
                     "y": n["y"], "p": n["p"], "cycles": n["cyc"] - t["cyc"]})

# model: same bytes, same starting registers, memory from the PRG
mem = bytearray(65536)
raw = prg.read_bytes()
load = raw[0] | raw[1] << 8
mem[load:load + len(raw) - 2] = raw[2:]
t0 = trace[0]
flags0 = sum(v for c, v in zip("NV-BDIZC", (128, 64, 32, 16, 8, 4, 2, 1)) if t0["p"][ "NV-BDIZC".index(c)] == c)
cpu = CPU(mem, t0["pc"], t0["a"], t0["x"], t0["y"], t0["sp"], flags0)
mismatch = []
model = []
for i, m in enumerate(measured):
    c0 = cpu.cycles
    info = cpu.step()
    got = {"a": cpu.a, "x": cpu.x, "y": cpu.y, "p": cpu.flags_str().replace("B", "."), "cycles": cpu.cycles - c0}
    mp = m["p"].replace("B", ".")
    model.append(dict(got, ea=info["ea"], crossed=info["crossed"], taken=info.get("taken")))
    for k in ("a", "x", "y", "cycles"):
        if got[k] != m[k]:
            mismatch.append((i, m["text"], k, got[k], m[k]))
    if got["p"] != mp:
        mismatch.append((i, m["text"], "p", got["p"], mp))
facts["lab_instructions"] = len(measured)
facts["lab_mismatches"] = mismatch
assert not mismatch, mismatch[:10]


def section(start, end):
    return [dict(measured[i], **{k: model[i][k] for k in ("ea", "crossed", "taken")})
            for i in range(len(measured)) if L[start] <= measured[i]["pc"] < L[end]]


lab = {k: section(k, e) for k, e in (("ex_acc", "ex_nz"), ("ex_nz", "ex_cv"), ("ex_cv", "ex_cmp"),
                                     ("ex_cmp", "ex_modes"), ("ex_modes", "ex_branch"),
                                     ("ex_branch", "lab_end"))}
(BUILD / "lab.json").write_text(json.dumps(lab, indent=1), encoding="utf-8")
facts["labels"] = {k: f"${v:04X}" for k, v in L.items() if k.startswith(("ex_", "br_", "lab"))}

# ======================================================= the status strip
shutil.rmtree(REPO / "register_strip", ignore_errors=True)
write("register_strip/src/constants.asm", """\
; src/constants.asm - register strip
SCREEN_PTR = $fb            ; pointer pair $fb/$fc (free zero page)
COLOR_PTR  = $fd            ; pointer pair $fd/$fe (free zero page)
SCREEN     = $0400 + 12     ; row 0, column 12
COLOR_RAM  = $d800 + 12
BORDER     = $d020
BACKGROUND = $d021
STRIP_LEN  = 16
""")
STRIP_MAIN = """\
!cpu 6510
!to "build/strip.prg", cbm
!source "src/constants.asm"

""" + STUB + """
start:
    cld
    lda #<SCREEN
    sta SCREEN_PTR
    lda #>SCREEN
    sta SCREEN_PTR+1
    lda #<COLOR_RAM
    sta COLOR_PTR
    lda #>COLOR_RAM
    sta COLOR_PTR+1
    ldx #$00            ; X: which table entry
    ldy #$00            ; Y: offset from both pointers
draw_loop:
    lda strip_chars,x
    sta (SCREEN_PTR),y
    lda strip_colors,x
    sta (COLOR_PTR),y
    inx
    iny
    cpx #STRIP_LEN      ; the last flag producer before BNE
    bne draw_loop

    lda #$00
    sta BORDER
    lda #$06
    sta BACKGROUND
    rts

strip_chars:            ; screen codes: $30-$39 digits, $01-$06 A-F
    !byte $30,$31,$32,$33,$34,$35,$36,$37
    !byte $38,$39,$01,$02,$03,$04,$05,$06
strip_colors:           ; every color once, lightest print first (Table 1.5)
    !byte $01,$07,$0d,$0f,$03,$0a,$05,$0c
    !byte $0e,$08,$04,$0b,$02,$09,$06,$00
"""
write("register_strip/src/main.asm", STRIP_MAIN)
rc, msg, sprg, svs = build("register_strip")
assert rc == 0, msg
SL = labels(svs)
mon2 = BUILD / "mon_strip.txt"
mon2.write_text(f'trace exec {SL["draw_loop"]:04x}\ncommand 1 "m 00fb 00fe"\n', encoding="ascii")
run_vice(BUILD / "strip.png", cycles=8_000_000, autostart=sprg, moncommands=mon2, monlog=BUILD / "mon_strip.log")
slog = (BUILD / "mon_strip.log").read_text(encoding="latin-1")
ptr = re.search(r">C:00fb  ([0-9a-f]{2}) ([0-9a-f]{2}) ([0-9a-f]{2}) ([0-9a-f]{2})", slog)
facts["strip_pointers"] = ptr.group(0)[:22] if ptr else None
assert ptr and ptr.groups() == ("0c", "04", "0c", "d8"), slog[-600:]
facts["strip_size"] = sprg.stat().st_size

# a stale flag: one LDA between CPX and BNE
shutil.rmtree(REPO / "stale_flag", ignore_errors=True)
write("stale_flag/src/constants.asm", (REPO / "register_strip/src/constants.asm").read_text())
write("stale_flag/src/main.asm", STRIP_MAIN.replace('build/strip.prg', 'build/stale.prg').replace(
    "    cpx #STRIP_LEN      ; the last flag producer before BNE\n",
    "    cpx #STRIP_LEN\n    lda #$20            ; BUG: LDA now produces Z for BNE\n"))
rc, msg, bprg, _ = build("stale_flag")
assert rc == 0, msg
run_vice(BUILD / "stale.png", cycles=8_000_000, autostart=bprg)

# a branch that is too far
shutil.rmtree(REPO / "far_branch", ignore_errors=True)
write("far_branch/src/main.asm", """\
!cpu 6510
!to "build/far.prg", cbm
* = $c000
    cmp #$28
    bcc below           ; 130 bytes away: out of range
    !fill 130, $ea      ; stands for a long block of code
below:
    rts
""")
rc, msg, _, _ = build("far_branch")
facts["far_branch"] = {"rc": rc, "msg": msg}
write("far_branch/src/fixed.asm", """\
!cpu 6510
!to "build/far_fixed.prg", cbm
* = $c000
    cmp #$28
    bcs not_below       ; inverted condition jumps over the JMP
    jmp below
not_below:
    !fill 130, $ea
below:
    rts
""")
rc2, msg2 = acme("src/fixed.asm", None, REPO / "far_branch", ("--strict-segments",))
assert rc2 == 0, msg2

for n in ("strip", "stale"):
    to_print(BUILD / f"{n}.png", BUILD / f"fig_{n}.png", scale=3, crop=None)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k != "labels"}, indent=1))
