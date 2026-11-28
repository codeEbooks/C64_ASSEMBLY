"""Chapter 27: Loader Switchboard. One loader interface (A = asset in, carry + end address or error
code out) in front of two backends: the KERNAL (LOAD from a 1541) and a 'fast' reference driver.
The first edition's KERNAL backend could never succeed: its file names were written in upper case
in !pet (shifted PETSCII, plus a '_'), and it treated READST = $40 (end of file) as an error.
This edition fixes both, adds a status line, and benchmarks both backends on identical work."""
import json
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, VICE_BIN, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from testfeed import DOWN, FIRE, IDLE, LEFT, RIGHT, UP, events, feed, monitor_file  # noqa: E402

REPO = ED2 / "repo" / "ch27"
BUILD = ED2 / "build" / "ch27"
BUILD.mkdir(parents=True, exist_ok=True)
SD = ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch27_loader_switchboard"
ED1 = (SD / "loader_switchboard.asm").read_text(encoding="utf-8")
PAY = {k: (SD / f"switch_{k}.asm").read_text(encoding="utf-8") for k in "ab"}
C1541 = VICE_BIN / "c1541.exe"
facts = {}
press = lambda v: [(1, v), (50, IDLE)]  # noqa: E731
SCRIPT = ([(30, IDLE)] + press(RIGHT) + press(UP) + press(LEFT) + press(RIGHT) + press(DOWN) + press(FIRE)
          + press(LEFT) + [(30, IDLE)])
STEPS = ["start: fast, A", "right: B", "up: KERNAL backend", "left: A", "right: B", "down: fast backend",
         "fire: fast driver off", "left: A"]


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


def c1541(*args):
    r = subprocess.run([str(C1541), *map(str, args)], capture_output=True, text=True)
    return r.stdout + r.stderr


def add_test(s, name):
    s = rep(s, '!to "loader_switchboard.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    s = rep(s, "JOY2            = $dc00", "!ifdef TEST {\nJOY2            = test_joy\n} else {\nJOY2            = $dc00\n}")
    s = rep(s, "main_loop:\n    jsr wait_frame\n", "main_loop:\n    jsr wait_frame\n!ifdef TEST {\n    jsr test_feed\n}\n")
    s = rep(s, "fast_signature: !byte", feed(SCRIPT) + "fast_signature: !byte")
    return s


# ---- payloads ------------------------------------------------------------------------------------------
pdir = REPO / "payloads"
write_project(pdir, {f"src/switch_{k}.asm": rep(PAY[k], f'!to "switch_{k}.prg", cbm', f'!to "build/switch{k}.prg", cbm')
                     for k in "ab"})
(pdir / "build").mkdir(exist_ok=True)
pay = {}
for k in "ab":
    rc, msg = acme(f"src/switch_{k}.asm", None, pdir)
    assert rc == 0, msg
    pay[k] = (pdir / f"build/switch{k}.prg").read_bytes()

# ---- the second edition ---------------------------------------------------------------------------------
e2 = ED1
e2 = rep(e2, 'name_a: !pet "SWITCH_A"', 'name_a: !pet "switcha"     ; lower case in !pet: the usual capitals on disk')
e2 = rep(e2, 'name_b: !pet "SWITCH_B"', 'name_b: !pet "switchb"')
e2 = rep(e2, "    jsr READST\n    bne @error\n", "    jsr READST\n    and #%10111111          ; bit 6 = end of file, normal after LOAD\n"
         "    bne @error\n")
# a status line, so that the screen says what the border colors only hint at
e2 = rep(e2, "    lda #0\n    sta MSGFLG\n    rts\n", "    lda #0\n    sta MSGFLG\n    jsr draw_labels\n    rts\n")
e2 = rep(e2, "    lda #2\n    sta VIC_BORDER\n    rts\n", "    lda #2\n    sta VIC_BORDER\n    jmp show_status\n")
e2 = rep(e2, "    and #$0f\n    sta VIC_BG\n    rts\n", "    and #$0f\n    sta VIC_BG\n    jmp show_status\n")
e2 = rep(e2, "wait_frame:\n", """draw_labels:                ; clear the screen, print the fixed text
    ldx #0
@clear:
    lda #$20
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$300,x
    lda #0                  ; black text: the background shows the asset (white or red)
    sta COLOR_RAM,x
    sta COLOR_RAM+$100,x
    sta COLOR_RAM+$200,x
    sta COLOR_RAM+$300,x
    inx
    bne @clear
    ldx #39
@text:
    lda title_text,x
    sta SCREEN,x
    lda help_text,x
    sta SCREEN+40,x
    lda status_text,x
    sta SCREEN+160,x
    lda status_text+40,x
    sta SCREEN+200,x
    dex
    bpl @text
    rts

show_status:                ; asset, backends, error and counters as hex
    lda selected_asset
    clc
    adc #1
    sta SCREEN+160+6
    lda requested_backend
    jsr backend_letter
    sta SCREEN+160+14
    lda actual_backend
    jsr backend_letter
    sta SCREEN+160+20
    lda fast_enabled
    ora #$30
    sta SCREEN+160+27
    ldx #200+4
    lda error_code
    jsr hex_out
    ldx #200+11
    lda success_count
    jsr hex_out
    ldx #200+20
    lda failure_count
    jsr hex_out
    ldx #200+33
    lda fallback_count
    jsr hex_out
    rts
backend_letter:             ; 0 = k(ernal), 1 = f(ast)
    beq +
    lda #6
    rts
+   lda #11
    rts
hex_out:                    ; A as two hex digits at SCREEN+X (X < 256)
    pha
    lsr
    lsr
    lsr
    lsr
    jsr nibble
    sta SCREEN,x
    pla
    and #$0f
    jsr nibble
    sta SCREEN+1,x
    rts
nibble:
    cmp #10
    bcc +
    sbc #9
    rts
+   adc #$30
    rts
title_text:  !scr "loader switchboard: one abi, two drivers"
help_text:   !scr "l/r asset  up kernal  down fast fire off"
status_text: !scr "asset:-  want:- got:- fast:-            "
             !scr "err:--  ok:--  fail:--  fallback:--     "

wait_frame:
""")
e2_unaligned = e2
e2 = rep(e2, "fast_vector:    !word fetch_reference",
         "!align 1, 0                 ; JMP (vector) must not start at $xxFF: the 6510 would take\n"
         "fast_vector:    !word fetch_reference   ; the high byte from $xx00 of the same page")
NAMES = {"ed1": "loader_switchboard_ed1", "ed2": "loader_switchboard"}
# the crash this alignment prevents: the same source without it, in the test build
_d = REPO / "unaligned_probe"
write_project(_d, {"src/main.asm": add_test(e2_unaligned, "probe")})
(_d / "build").mkdir(exist_ok=True)
acme("src/main.asm", None, _d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
facts["unaligned_vector"] = f"${labels(_d / 'build/test.vs')['fast_vector']:04X}"
import shutil as _sh  # noqa: E402
_sh.rmtree(_d)
for ed, src in (("ed1", ED1), ("ed2", e2)):
    d = REPO / NAMES[ed]
    write_project(d, {"src/main.asm": add_test(src, NAMES[ed])})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    facts[f"{ed}_size"] = prg.stat().st_size
    rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
    assert "Error" not in msg, msg

# ---- disk -------------------------------------------------------------------------------------------------------
BLANK = BUILD / "blank.d64"
if not BLANK.exists():
    c1541("-format", "switchboard,27", "d64", BLANK)
DISK = BUILD / "switchboard.d64"
shutil.copy(BLANK, DISK)
for k in "ab":
    t = BUILD / "upload.bin"
    t.write_bytes(pay[k])
    c1541(DISK, "-write", t, f"switch{k}")
facts["directory"] = [l.strip() for l in c1541(DISK, "-list").splitlines() if l.strip()[:1].isdigit()]


# ---- runs ---------------------------------------------------------------------------------------------------------
def run(ed, png=None, cycles=40_000_000):
    d = REPO / NAMES[ed]
    lb = labels(d / "build/test.vs")
    monitor_file(BUILD / "mon.txt", [(lb["fetch_selected"], None), (lb["validate_stage"], None),
                                     (lb["read_controls"], f"m {lb['fast_enabled']:04x} {lb['error_code']:04x}")])
    run_vice(png, cycles=cycles, autostart=d / "build/test.prg", moncommands=BUILD / "mon.txt", monlog=BUILD / "mon.log",
             extra=("-8", str(DISK)), timeout=600)
    ev = events((BUILD / "mon.log").read_text(encoding="latin-1"), {1: "fetch", 2: "validate", 3: "state"})
    reqs, prev = [], None
    pending = None
    for e in ev:
        if e["name"] == "fetch":
            pending = {"start": e["cycle"]}
        elif e["name"] == "validate" and pending is not None:
            pending["fetch_cycles"] = e["cycle"] - pending["start"]
        elif e["name"] == "state":
            m = e["mem"]
            st = {"fast": m[0], "want": "fast" if m[1] else "KERNAL", "got": "fast" if m[2] else "KERNAL",
                  "asset": "AB"[m[3]], "active": m[4], "fallback": m[5], "ok": m[6], "fail": m[7], "error": f"${m[8]:02X}"}
            if pending is not None:
                st["fetch_cycles"] = pending.get("fetch_cycles")
                st["cycle"] = e["cycle"]
                reqs.append(st)
                pending = None
    return reqs


results = {ed: run(ed) for ed in ("ed1", "ed2")}
for ed, rs in results.items():
    print(ed, [(s, r["got"], r["error"], r["ok"], r["fail"], r["fallback"], r["fetch_cycles"]) for s, r in zip(STEPS, rs)])
facts["requests"] = {ed: [{k: v for k, v in r.items() if k != "cycle"} for r in rs] for ed, rs in results.items()}
r2 = results["ed2"]
run("ed2", png=BUILD / "ed2_kernal.png", cycles=r2[3]["cycle"] + 40000)
run("ed1", png=BUILD / "ed1_kernal.png", cycles=results["ed1"][3]["cycle"] + 40000)
run("ed2", png=BUILD / "ed2_fallback.png", cycles=r2[7]["cycle"] + 40000)
side_by_side([BUILD / "ed1_kernal.png", BUILD / "ed2_kernal.png"], BUILD / "fig_kernal.png", scale=2, crop=None)
side_by_side([BUILD / "ed2_kernal.png", BUILD / "ed2_fallback.png"], BUILD / "fig_ed2.png", scale=2, crop=None)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k != "requests"}, indent=1))
