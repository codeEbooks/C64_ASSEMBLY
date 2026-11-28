"""Chapter 18: Crossfire Lab. The first edition wrote seven count-down loops as 'dex ... bne loop' with a
load or ORA in between, so Z came from the data, not from X: drones and projectiles were never reset and
the HUD loop never ended. This edition fixes the seven loops, then fights a scripted battle and logs
every hit."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch18"
BUILD = ED2 / "build" / "ch18"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch18_crossfire_lab/crossfire_lab.asm").read_text(encoding="utf-8")
BROKEN = ["timer_flash_loop", "respawn_clear_projectiles", "reset_drones", "reset_projectiles",
          "render_copy_drones", "render_copy_projectiles", "render_drone_health"]


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


# ---- the first edition --------------------------------------------------------
old = rep(ed1, '!to "crossfire_lab.prg", cbm', '!cpu 6510\n!to "build/crossfire_ed1.prg", cbm')
write_project(REPO / "crossfire_ed1", {"src/main.asm": old})
rc, msg, oprg, ovs = build(REPO / "crossfire_ed1")
assert rc == 0, msg
OL = labels(ovs)
mon = BUILD / "mon_ed1.txt"
mon.write_text(f'trace exec {OL["main"]:04x}\ntrace exec {OL["render_hud"]:04x}\n', encoding="ascii")
run_vice(BUILD / "ed1.png", cycles=6_000_000, autostart=oprg, moncommands=mon, monlog=BUILD / "mon_ed1.log")
lg = (BUILD / "mon_ed1.log").read_text(encoding="latin-1")
facts["ed1_frames"] = lg.count(f"Trace  exec {OL['main']:04x}")
facts["ed1_hud_calls"] = lg.count(f"Trace  exec {OL['render_hud']:04x}")

# ---- the repair: Z must come from X ------------------------------------------------
lines = ed1.splitlines()
out, fixed = [], []
for i, l in enumerate(lines):
    m = re.match(r"\s+bne\s+(\w+)\s*$", l)
    if m and m.group(1) in BROKEN:
        out.append("    cpx #0                  ; Z from X, not from the last load (first-edition bug)")
        fixed.append(m.group(1))
    out.append(l)
assert sorted(fixed) == sorted(BROKEN), fixed
src = "\n".join(out) + "\n"
src = rep(src, '!to "crossfire_lab.prg", cbm', '!cpu 6510\n!to "build/crossfire_lab.prg", cbm')
src = rep(src, "JOY2         = $dc00", "!ifdef TEST {\nJOY2         = test_joy\n} else {\nJOY2         = $dc00\n}")
src = rep(src, "    jsr snapshot_input\n", "!ifdef TEST {\n    ldx tick\n    lda script,x\n    sta test_joy\n    inc tick\n}\n    jsr snapshot_input\n")
src = rep(src, "input_now: !byte 0", """tick: !byte 0
test_joy: !byte $ff
!ifdef TEST {
FIRE = $ef
script:                     ; facing right, on the middle drone's row
    !for k, 1, 8 { !byte FIRE, FIRE
                   !fill 10, $ff }
    !fill 6, $fe            ; up ...
    !fill 30, $fe
    !for k, 1, 6 { !byte FIRE, FIRE
                   !fill 10, $ff }
    !fill 32, $ff
}
input_now: !byte 0""")
write_project(REPO / "crossfire_lab", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "crossfire_lab")
assert rc == 0, msg
d = REPO / "crossfire_lab"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/crossfire_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/crossfire_test.vs"))
assert rc == 0, msg
TL = labels(d / "build/crossfire_test.vs")
mon2 = BUILD / "mon_hits.txt"
mon2.write_text(f'trace exec {TL["main"]:04x}\n'
                f'trace exec {TL["hit_ready"]:04x}\ncommand 2 "m {TL["tick"]:04x} {TL["tick"]:04x}"\n'
                f'trace exec {TL["hit_ready"]:04x}\ncommand 3 "m {TL["hit_kind"]:04x} {TL["hit_faction"]:04x}"\n'
                f'trace exec {TL["damage_done"]:04x}\ncommand 4 "m {TL["drone_health"]:04x} {TL["drone_health"] + 2:04x}"\n',
                encoding="ascii")
run_vice(None, cycles=8_000_000, autostart=d / "build/crossfire_test.prg", moncommands=mon2, monlog=BUILD / "mon_hits.log")
hl = (BUILD / "mon_hits.log").read_text(encoding="latin-1").replace(chr(13), "")
frames = [int(x) for x in re.findall(rf"#1 \(Trace  exec {TL['main']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", hl, re.M)]
ticks = [int(x, 16) for x in re.findall(rf">C:{TL['tick']:04x}  ([0-9a-f]{{2}})", hl)]
kinds = [[int(v, 16) for v in m.split()[:4]] for m in re.findall(rf">C:{TL['hit_kind']:04x}((?:  ?[0-9a-f]{{2}})+)", hl)]
healths = [[int(v, 16) for v in m.split()[:3]] for m in re.findall(rf">C:{TL['drone_health']:04x}((?:  ?[0-9a-f]{{2}})+)", hl)]
facts["frames_run"] = len(frames)
facts["hits"] = [{"frame": t, "target": "player" if k[0] == 0 else f"drone {k[1]}", "damage": k[2],
                  "drones_after": h} for t, k, h in zip(ticks, kinds, healths)]
for k in (30, 200):
    run_vice(BUILD / f"fight_{k}.png", cycles=frames[k] + 3000, autostart=d / "build/crossfire_test.prg")
side_by_side([BUILD / "fight_30.png", BUILD / "fight_200.png"], BUILD / "fig_fight.png", scale=2)
side_by_side([BUILD / "ed1.png", BUILD / "fight_30.png"], BUILD / "fig_ed1.png", scale=2)
facts["size"] = prg.stat().st_size
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
