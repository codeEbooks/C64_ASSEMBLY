"""Chapter 19: Session Shell. A test build replaces the joystick with a small autopilot that collects
three pickups, then walks into hazards until the game is over, and starts again. VICE logs every
state change with health, lives and score; screenshots show each state."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch19"
BUILD = ED2 / "build" / "ch19"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch19_session_shell/session_shell.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


src = rep(ed1, '!to "session_shell.prg", cbm', '!cpu 6510\n!to "build/session_shell.prg", cbm')
src = rep(src, "JOY2            = $dc00", "!ifdef TEST {\nJOY2            = test_joy\n} else {\nJOY2            = $dc00\n}")
src = rep(src, "main_loop:\n    jsr wait_frame\n", "main_loop:\n    jsr wait_frame\n!ifdef TEST {\n    jsr autopilot\n}\n")
src = rep(src, "game_state:         !byte $ff", """test_joy:           !byte $ff
!ifdef TEST {
; A test-only autopilot: it plays through the joystick byte, never by touching the game's state.
autopilot:
    lda game_state
    cmp #STATE_PLAY
    beq ap_play
    lda frame_counter       ; outside PLAY: a short fire press every 32 frames
    and #31
    bne ap_idle
    lda #$ef
    sta test_joy
    rts
ap_idle:
    lda #$ff
    sta test_joy
    rts
ap_play:
    lda score_hi            ; three pickups first (score $0030) ...
    bne ap_hazard
    lda score_lo
    cmp #$30
    bcs ap_hazard
    lda pickup_x
    sta ap_tx
    lda pickup_y
    sta ap_ty
    jmp ap_steer
ap_hazard:                  ; ... then walk into the hazard
    lda hazard_x
    sta ap_tx
    lda hazard_y
    sta ap_ty
ap_steer:
    lda #$ff
    sta ap_joy
    lda player_x
    cmp ap_tx
    beq ap_y
    bcs +
    lda ap_joy
    and #$f7                ; right
    sta ap_joy
    jmp ap_y
+   lda ap_joy
    and #$fb                ; left
    sta ap_joy
ap_y:
    lda player_y
    cmp ap_ty
    beq ap_done
    bcs +
    lda ap_joy
    and #$fd                ; down
    sta ap_joy
    jmp ap_done
+   lda ap_joy
    and #$fe                ; up
    sta ap_joy
ap_done:
    lda ap_joy
    sta test_joy
    rts
ap_tx:  !byte 0
ap_ty:  !byte 0
ap_joy: !byte 0
}
game_state:         !byte $ff""")
write_project(REPO / "session_shell", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "session_shell")
assert rc == 0, msg
d = REPO / "session_shell"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/session_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/session_test.vs"))
assert rc == 0, msg
TL = labels(d / "build/session_test.vs")
mon = BUILD / "mon_states.txt"
mon.write_text(f'trace exec {TL["main_loop"]:04x}\n'
               f'trace exec {TL["set_state"]:04x}\ncommand 2 "r"\n'
               f'trace exec {TL["set_state"]:04x}\ncommand 3 "m {TL["health"]:04x} {TL["score_hi"]:04x}"\n'
               f'trace exec {TL["set_state"]:04x}\ncommand 4 "m {TL["high_score_lo"]:04x} {TL["high_score_hi"]:04x}"\n',
               encoding="ascii")
run_vice(None, cycles=40_000_000, autostart=d / "build/session_test.prg", moncommands=mon, monlog=BUILD / "mon_states.log")
lg = (BUILD / "mon_states.log").read_text(encoding="latin-1").replace(chr(13), "")
frames = [int(x) for x in re.findall(rf"#1 \(Trace  exec {TL['main_loop']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", lg, re.M)]
calls = re.findall(rf"#2 \(Trace  exec {TL['set_state']:04x}\).*\n\.C:[0-9a-f]{{4}} .*- A:([0-9A-Fa-f]{{2}}).* (\d+)$", lg, re.M)
dumps = [[int(v, 16) for v in m.split()[:4]] for m in re.findall(rf">C:{TL['health']:04x}((?:  ?[0-9a-f]{{2}})+)", lg)]
dumps2 = []
for i, l in enumerate(lg.splitlines()):
    if l.startswith(f">C:{TL['health']:04x}"):
        nxt = lg.splitlines()[i + 1]
        m = re.match(r">C:[0-9a-f]{4}((?:  ?[0-9a-f]{2})+)", nxt)
        dumps2.append(int(m.group(1).split()[0], 16) if m else None)
his = [[int(v, 16) for v in m.split()[:2]] for m in re.findall(rf">C:{TL['high_score_lo']:04x}((?:  ?[0-9a-f]{{2}})+)", lg)]
NAMES = ["TITLE", "PLAY", "PAUSE", "LIFE LOST", "GAME OVER"]
rows = []
for (a, cyc), dmp, shi, hi in zip(calls, dumps, dumps2, his):
    frame = sum(1 for f in frames if f <= int(cyc))
    a = int(a, 16)
    if a > 4:
        continue
    rows.append({"frame": frame, "to": NAMES[a], "health": dmp[0], "lives": dmp[1],
                 "score": f"{shi:02X}{dmp[3]:02X}" if shi is not None else "?", "high": f"{hi[1]:02X}{hi[0]:02X}",
                 "cycle": int(cyc)})
facts["changes"] = rows[:16]
first = {}
for r in rows:
    first.setdefault(r["to"], r)
first["TITLE"] = [r for r in rows if r["to"] == "TITLE"][1]   # the first title lasts one frame only
for k, r in first.items():
    run_vice(BUILD / f"state_{k.replace(' ', '_').lower()}.png", cycles=r["cycle"] + 40000,
             autostart=d / "build/session_test.prg")
play = next(r for r in rows if r["to"] == "PLAY")
run_vice(BUILD / "state_playing.png", cycles=play["cycle"] + 19656 * 120, autostart=d / "build/session_test.prg")
side_by_side([BUILD / "state_title.png", BUILD / "state_playing.png"], BUILD / "fig_a.png", scale=2)
side_by_side([BUILD / "state_life_lost.png", BUILD / "state_game_over.png"], BUILD / "fig_b.png", scale=2)
facts["size"] = prg.stat().st_size
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
