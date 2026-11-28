"""Chapter 17: State Hunt. A scripted player walks into the guards' range, fires a stun pulse and
retreats; VICE logs every enemy's state every frame; the generator draws the log as a telemetry strip,
counts transitions and photographs the arena."""
import json
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch17"
BUILD = ED2 / "build" / "ch17"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch17_state_hunt/state_hunt.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


src = rep(ed1, '!to "state_hunt.prg", cbm', '!cpu 6510\n!to "build/state_hunt.prg", cbm')
src = rep(src, "JOY2         = $dc00", "!ifdef TEST {\nJOY2         = test_joy\n} else {\nJOY2         = $dc00\n}")
src = rep(src, "    jsr snapshot_input\n", "!ifdef TEST {\n    ldx tick\n    lda script,x\n    sta test_joy\n    inc tick\n}\n    jsr snapshot_input\n")
src = rep(src, "player_x:       !byte 0", """tick:           !byte 0
test_joy:       !byte $ff
!ifdef TEST {
script:
    !fill 36, $ff           ; stand still at (2,4): the guard hears and comes
    !fill 2, $ef            ; fire: stun pulse when it is close
    !fill 60, $fd           ; walk down ...
    !fill 60, $f7           ; ... and right
    !fill 98, $ff
}
player_x:       !byte 0""")
write_project(REPO / "state_hunt", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "state_hunt")
assert rc == 0, msg
d = REPO / "state_hunt"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/hunt_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/hunt_test.vs"))
assert rc == 0, msg
TL = labels(d / "build/hunt_test.vs")
mon = BUILD / "mon_ai.txt"
mon.write_text(f'trace exec {TL["render_hud"]:04x}\n'
               f'command 1 "m {TL["enemy_state"]:04x} {TL["enemy_state"] + 4:04x}"\n'
               f'trace exec {TL["render_hud"]:04x}\n'
               f'command 2 "m {TL["player_x"]:04x} {TL["player_health"]:04x}"\n', encoding="ascii")
run_vice(None, cycles=8_500_000, autostart=d / "build/hunt_test.prg", moncommands=mon, monlog=BUILD / "mon_ai.log")
lg = (BUILD / "mon_ai.log").read_text(encoding="latin-1").replace(chr(13), "")


def dumps(addr, n):
    """Every monitor dump that starts at addr, n bytes each (VICE prints 4 bytes per line)."""
    out = []
    lines = lg.splitlines()
    for i, l in enumerate(lines):
        if l.startswith(f">C:{addr:04x}"):
            bs = []
            for k in range(i, min(i + 3, len(lines))):
                m = re.match(r">C:([0-9a-f]{4})((?:  ?[0-9a-f]{2})+)", lines[k])
                if not m:
                    break
                bs += [int(x, 16) for x in m.group(2).split()[:4]]
            out.append(bs[:n])
    return out


states = dumps(TL["enemy_state"], 5)
player = dumps(TL["player_x"], 3)
stamps = [int(x) for x in re.findall(rf"#1 \(Trace  exec {TL['render_hud']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", lg, re.M)]
n = min(len(states), len(player), 256)
states, player = states[:n], player[:n]
facts["frames"] = n
NAMES = ["patrol", "alert", "chase", "search", "stunned"]
changes = []
for e in range(5):
    prev = None
    for f, s in enumerate(states):
        if s[e] != prev:
            changes.append({"frame": f, "enemy": e, "state": NAMES[s[e]] if s[e] < 5 else str(s[e])})
            prev = s[e]
facts["changes"] = changes
facts["health"] = sorted(set(p[2] for p in player))

# telemetry strip: one row per enemy, one column per frame
GREY = [235, 175, 0, 105, 55]
W, H, ROWH, LEFT = 4, 5, 26, 70
img = Image.new("L", (LEFT + n * W + 10, 5 * ROWH + 70), 255)
dr = ImageDraw.Draw(img)
for e in range(5):
    y = e * ROWH + 4
    dr.text((4, y + 7), f"enemy {e}", fill=0)
    for f, s in enumerate(states):
        dr.rectangle([LEFT + f * W, y, LEFT + f * W + W - 1, y + ROWH - 6], fill=GREY[min(s[e], 4)])
for t in range(0, n, 50):
    dr.line([(LEFT + t * W, 5 * ROWH), (LEFT + t * W, 5 * ROWH + 5)], fill=0)
    dr.text((LEFT + t * W - 4, 5 * ROWH + 8), str(t), fill=0)
lx = LEFT
for k, nm in enumerate(NAMES):
    dr.rectangle([lx, 5 * ROWH + 30, lx + 14, 5 * ROWH + 44], fill=GREY[k], outline=0)
    dr.text((lx + 20, 5 * ROWH + 32), nm, fill=0)
    lx += 110
img = img.resize((img.width * 2, img.height * 2), Image.NEAREST)
img.save(BUILD / "fig_telemetry.png", dpi=(300, 300))

# screenshots: before the stun and while the guards are stunned
fire_frame = 37
first_stun = next((c["frame"] for c in changes if c["state"] == "stunned"), None)
facts["first_stun_frame"] = first_stun
for k in (fire_frame - 10, (first_stun or fire_frame) + 5):
    run_vice(BUILD / f"hunt_{k}.png", cycles=stamps[k] + 2000, autostart=d / "build/hunt_test.prg")
facts["shot_frames"] = [fire_frame - 10, (first_stun or fire_frame) + 5]
side_by_side([BUILD / f"hunt_{facts['shot_frames'][0]}.png", BUILD / f"hunt_{facts['shot_frames'][1]}.png"],
             BUILD / "fig_hunt.png", scale=2)
facts["size"] = prg.stat().st_size
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k != "changes"}, indent=1))
print(len(changes), changes[:30])
