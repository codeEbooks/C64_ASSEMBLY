"""Chapter 15: Frame Forge. Fixes the first edition's state labels (upper-case !scr, and a '!byte 0'
hidden behind a ';'), drives the game with a scripted joystick through TITLE, PLAY, PAUSE and GAME OVER,
and counts fixed simulation steps per second on PAL and NTSC."""
import json
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, X64SC, acme, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch15"
BUILD = ED2 / "build" / "ch15"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch15_frame_forge/frame_forge.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


old = rep(ed1, '!to "frame_forge.prg", cbm', '!cpu 6510\n!to "build/forge_ed1.prg", cbm')
write_project(REPO / "forge_ed1", {"src/main.asm": old})
rc, msg, oprg, _ = build(REPO / "forge_ed1")
assert rc == 0, msg
run_vice(BUILD / "ed1.png", cycles=6_000_000, autostart=oprg)

src = rep(ed1, '!to "frame_forge.prg", cbm', '!cpu 6510\n!to "build/frame_forge.prg", cbm')
src = rep(src, '''text_title: !scr "TITLE"; !byte 0
text_play:  !scr "PLAY"; !byte 0
text_pause: !scr "PAUSE"; !byte 0
text_over:  !scr "GAME OVER"; !byte 0''', '''text_title: !scr "title", 0      ; lower case: see Chapter 1
text_play:  !scr "play", 0
text_pause: !scr "pause", 0
text_over:  !scr "game over", 0''')
src = rep(src, "    sta SCREEN+80,x\n", "    sta SCREEN+200,x        ; row 5 (the first edition used row 2, inside the panel)\n")
src = rep(src, "    sta SCREEN+80,y\n", "    sta SCREEN+200,y\n")
src = rep(src, "JOY2        = $dc00", "!ifdef TEST {\nJOY2        = test_joy\n} else {\nJOY2        = $dc00\n}")
src = rep(src, "    jsr snapshot_input\n", "!ifdef TEST {\n    ldx tick\n    lda script,x\n    sta test_joy\n    inc tick\n}\n    jsr snapshot_input\n")
src = rep(src, "frame_hz:        !byte 0", """tick:            !byte 0
test_joy:        !byte $ff
!ifdef TEST {
script:
    !fill 30, $ff           ; TITLE
    !fill 2, $ef            ; fire -> PLAY
    !fill 10, $f7           ; right: x 160 -> 180
    !fill 8, $ff
    !fill 2, $ef            ; fire -> PAUSE
    !fill 30, $ff
    !fill 2, $ef            ; fire -> PLAY
    !fill 120, $ff          ; an enemy reaches the player: GAME OVER
    !fill 2, $ef            ; fire -> TITLE
    !fill 50, $ff
}
frame_hz:        !byte 0""")
write_project(REPO / "frame_forge", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "frame_forge")
assert rc == 0, msg
d = REPO / "frame_forge"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/forge_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/forge_test.vs"))
assert rc == 0, msg
TL = labels(d / "build/forge_test.vs")
mon = BUILD / "mon_states.txt"
mon.write_text(f'trace exec {TL["main"]:04x}\n'
               f'trace exec {TL["show_state"]:04x}\ncommand 2 "m {TL["tick"]:04x} {TL["tick"]:04x}"\n'
               f'trace exec {TL["show_state"]:04x}\ncommand 3 "m {TL["game_state"]:04x} {TL["game_state"]:04x}"\n',
               encoding="ascii")
run_vice(None, cycles=10_000_000, autostart=d / "build/forge_test.prg", moncommands=mon, monlog=BUILD / "mon_states.log")
lg = (BUILD / "mon_states.log").read_text(encoding="latin-1").replace(chr(13), "")
frames = [int(x) for x in re.findall(rf"#1 \(Trace  exec {TL['main']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", lg, re.M)]
ticks = [int(x, 16) for x in re.findall(rf">C:{TL['tick']:04x}  ([0-9a-f]{{2}})", lg)]
states = [int(x, 16) for x in re.findall(rf">C:{TL['game_state']:04x}  ([0-9a-f]{{2}})", lg)]
names = ["TITLE", "PLAY", "PAUSE", "GAME OVER"]
facts["transitions"] = [{"frame": t, "state": names[s]} for t, s in zip(ticks, states)]
shots = {"title": 20, "play": 45, "pause": 70}
over = next(t["frame"] for t in facts["transitions"] if t["state"] == "GAME OVER")
shots["over"] = over + 5
for k, fr in shots.items():
    run_vice(BUILD / f"{k}.png", cycles=frames[fr] + 3000, autostart=d / "build/forge_test.prg")
side_by_side([BUILD / "title.png", BUILD / "play.png"], BUILD / "fig_a.png", scale=2)
side_by_side([BUILD / "pause.png", BUILD / "over.png"], BUILD / "fig_b.png", scale=2)
side_by_side([BUILD / "ed1.png", BUILD / "title.png"], BUILD / "fig_ed1.png", scale=2, crop=None)
facts["shots"] = shots


# ---- fixed steps per second on PAL and NTSC --------------------------------------
def steps(ntsc):
    m = BUILD / "mon_steps.txt"
    m.write_text(f'trace exec {TL["main"]:04x}\ntrace exec {TL["update_game"]:04x}\n', encoding="ascii")
    cmd = [str(X64SC), "-default", "-silent", "-warp", "-sounddev", "dummy", "+autostart-delay-random",
           "-autostartprgmode", "1", "-autostart", str((d / "build/forge_test.prg").resolve()),
           "-moncommands", str(m.resolve()), "-monlog", "-monlogname", str((BUILD / "mon_steps.log").resolve()),
           "-limitcycles", "9000000"]
    if ntsc:
        cmd.insert(3, "-ntsc")
    (BUILD / "mon_steps.log").unlink(missing_ok=True)
    subprocess.run(cmd, capture_output=True, timeout=300)
    t = (BUILD / "mon_steps.log").read_text(encoding="latin-1")
    return t.count(f"Trace  exec {TL['main']:04x}"), t.count(f"Trace  exec {TL['update_game']:04x}")


for std, ntsc in (("PAL", False), ("NTSC", True)):
    f, s = steps(ntsc)
    facts[f"{std}_frames_steps"] = [f, s]
facts["size"] = prg.stat().st_size
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
