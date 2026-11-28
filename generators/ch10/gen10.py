"""Chapter 10: Sprite Arena with a scripted-joystick test build, collision events logged in VICE,
sprite DMA measured with 1 and 8 sprites, and a ninth X bit that is never published."""
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import STUB, build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch10"
BUILD = ED2 / "build" / "ch10"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}

src = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch10_sprite_arena/sprite_arena.asm").read_text(encoding="utf-8")


def rep(s, a, b, count=1):
    assert a in s, a[:60]
    return s.replace(a, b, count)


src = rep(src, '!to "sprite_arena.prg", cbm', '!cpu 6510\n!to "build/sprite_arena.prg", cbm')
src = rep(src, "JOY2       = $dc00", "!ifdef TEST {\nJOY2       = test_joy     ; scripted input, one byte per frame\n} else {\nJOY2       = $dc00\n}")
src = rep(src, "@run:\n", "@run:\n!ifdef TEST {\n    ldx frame_no\n    lda script,x\n    sta test_joy\n    inc frame_no\n}\n")
src = rep(src, "    jsr detect_overlap\n    bcc @clear\n", "    jsr detect_overlap\n    bcc no_hit\non_hit:\n")
src = rep(src, "@clear:\n    lda #0\n    sta soft_hit", "no_hit:\n    lda #0\n    sta soft_hit")
src = rep(src, "* = SPR_DATA", """frame_no: !byte 0
test_joy: !byte $ff
!ifdef TEST {
RIGHT = $f7                 ; joystick byte with bit 3 low
IDLE  = $ff
script:
    !fill 200, RIGHT        ; walk right, towards the enemy
    !fill 56, IDLE
}
* = SPR_DATA""")
write_project(REPO / "sprite_arena", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "sprite_arena")
assert rc == 0, msg
facts["arena_size"] = prg.stat().st_size
d = REPO / "sprite_arena"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/arena_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/arena_test.vs"))
assert rc == 0, msg
AL = labels(d / "build/arena_test.vs")
mon = BUILD / "mon_hits.txt"
mon.write_text(f'trace exec {AL["on_hit"]:04x}\ncommand 1 "m {AL["frame_no"]:04x} {AL["frame_no"]:04x}"\n'
               f'trace exec {AL["on_hit"]:04x}\ncommand 2 "m {AL["hw_ss"]:04x} {AL["soft_hit"]:04x}"\n',
               encoding="ascii")
run_vice(None, cycles=9_000_000, autostart=d / "build/arena_test.prg", moncommands=mon, monlog=BUILD / "mon_hits.log")
log = (BUILD / "mon_hits.log").read_text(encoding="latin-1").replace(chr(13), "")
hit_frames = [int(x, 16) for x in re.findall(rf">C:{AL['frame_no']:04x}  ([0-9a-f]{{2}})", log)]
latches = [tuple(int(x, 16) for x in m.split()[:2]) for m in re.findall(rf">C:{AL['hw_ss']:04x}((?:  ?[0-9a-f]{{2}})+)", log)]
stamps = [int(x) for x in re.findall(rf"#1 \(Trace  exec {AL['on_hit']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", log, re.M)]
facts["hits"] = [{"frame": f, "d01e": f"%{l[0] & 3:02b}", "d01f": f"%{l[1] & 3:02b}"} for f, l in zip(hit_frames, latches)]
assert hit_frames, log[:500]
run_vice(BUILD / "hit.png", cycles=stamps[0] + 4000, autostart=d / "build/arena_test.prg")
run_vice(BUILD / "start.png", cycles=stamps[0] - 19656 * 40, autostart=d / "build/arena_test.prg")
side_by_side([BUILD / "start.png", BUILD / "hit.png"], BUILD / "fig_arena.png", scale=2, crop=None)

# ================================================ the ninth X bit, forgotten
nomsb = rep(src.replace("sprite_arena.prg", "no_msb.prg"), "    lda d010_shadow\n    sta $d010             ; publish both ninth bits once\n",
            "                          ; BUG: the ninth bits are computed but never published\n")
write_project(REPO / "no_msb", {"src/main.asm": nomsb})
for name, folder in (("arena_idle", "sprite_arena"), ("no_msb", "no_msb")):
    dd = REPO / folder
    (dd / "build").mkdir(exist_ok=True)
    rc, msg = acme("src/main.asm", None, dd, ("-DTEST=1", "-o", f"build/{name}.prg", "-f", "cbm",
                                             "--vicelabels", f"build/{name}.vs"))
    assert rc == 0, msg
# the enemy walks left to x=100, then right; it passes x=216 (screen x 256) about 196 frames in
NL = labels(REPO / "no_msb/build/no_msb.vs")
mon2 = BUILD / "mon_enemy.txt"
mon2.write_text(f'trace exec {NL["publish_sprites"]:04x}\ncommand 1 "m {NL["enemy_x"]:04x} {NL["enemy_x"]:04x}"\n',
                encoding="ascii")
run_vice(None, cycles=7_500_000, autostart=REPO / "no_msb/build/no_msb.prg", moncommands=mon2,
         monlog=BUILD / "mon_enemy.log")
elog = (BUILD / "mon_enemy.log").read_text(encoding="latin-1").replace(chr(13), "")
ex = [int(x, 16) for x in re.findall(rf">C:{NL['enemy_x']:04x}  ([0-9a-f]{{2}})", elog)]
es = [int(x) for x in re.findall(rf"Trace  exec {NL['publish_sprites']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", elog, re.M)]
k = next(i for i, x in enumerate(ex) if x >= 218 and i > 50)
facts["msb_frame"] = {"enemy_x": ex[k], "screen_x": ex[k] + 40}
for name, folder in (("arena_idle", "sprite_arena"), ("no_msb", "no_msb")):
    run_vice(BUILD / f"{name}.png", cycles=es[k] + 4000, autostart=REPO / folder / f"build/{name}.prg")
side_by_side([BUILD / "arena_idle.png", BUILD / "no_msb.png"], BUILD / "fig_msb.png", scale=2, crop=None)

# ===================================================== sprite DMA, measured
DMA = """!cpu 6510
!to "build/dma.prg", cbm
!ifndef SPRITES { SPRITES = 1 }
""" + STUB + """
; A 17-cycle loop runs with interrupts off and the screen blanked (no
; badlines).  SPRITES sprites are enabled on lines 100-120; VICE logs
; every pass, so a longer gap is a pass that lost cycles to sprite DMA.
start:
    sei
    lda $d011
    and #%11101111
    sta $d011
    ldx #7
-   lda #100
    sta $d001,x             ; Y of sprites 0-3 (odd registers)
    sta $d000,x             ; X of the same sprites: harmless here
    dex
    dex
    bpl -
    ldx #7
-   lda #100
    sta $d008,x             ; sprites 4-7
    sta $d009,x
    dex
    dex
    bpl -
    lda #(1 << SPRITES) - 1
    sta $d015
-   bit $d011               ; let one whole frame pass with DEN=0:
    bpl -                   ; wait for line 256+ ...
-   bit $d011
    bmi -                   ; ... then for line 0
-   lda $d012               ; start on line 90
    cmp #90
    bne -
count:
    inc counter             ; 6
    lda $d012               ; 4
    cmp #130                ; 2
    bne count               ; 3 -> 15 cycles per pass
    lda #0
    sta $d015
    lda $d011
    ora #%00010000
    sta $d011
    cli
    rts
counter: !byte 0
"""
write_project(REPO / "sprite_dma", {"src/main.asm": DMA})
dd = REPO / "sprite_dma"
(dd / "build").mkdir(exist_ok=True)
dma = {}
for n in (0, 1, 8):
    rc, msg = acme("src/main.asm", None, dd, (f"-DSPRITES={n}", "-o", f"build/dma{n}.prg", "-f", "cbm",
                                             "--vicelabels", f"build/dma{n}.vs"))
    assert rc == 0, msg
    DL = labels(dd / f"build/dma{n}.vs")
    m = BUILD / f"mon_dma{n}.txt"
    m.write_text(f'trace exec {DL["count"]:04x}\n', encoding="ascii")
    run_vice(None, cycles=3_200_000, autostart=dd / f"build/dma{n}.prg", moncommands=m, monlog=BUILD / f"mon_dma{n}.log")
    lg = (BUILD / f"mon_dma{n}.log").read_text(encoding="latin-1").replace(chr(13), "")
    st = [int(x) for x in re.findall(rf"^\.C:{DL['count']:04x} .* (\d+)$", lg, re.M)]
    gaps = [b - a for a, b in zip(st, st[1:])]
    total = st[-1] - st[0]
    lines = 40                                   # lines 90-129
    passes = len(gaps)
    dma[n] = {"gaps": dict(Counter(gaps)), "passes": passes, "cycles": total}
facts["dma"] = dma
base = dma[0]["cycles"]
facts["dma_stolen"] = {n: dma[n]["cycles"] - base for n in (1, 8)}
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
