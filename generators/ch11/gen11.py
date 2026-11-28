"""Chapter 11: Scrolling Outpost. The first edition placed screen B at $0800, on top of its own code;
here it moves to $3400. A scripted-joystick test build scrolls the world, VICE logs the camera, the
split and the page flips, and screenshots show the HUD standing still while the ground moves."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch11"
BUILD = ED2 / "build" / "ch11"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch11_scrolling_outpost/scrolling_outpost.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


# ---- the first edition, unchanged, as an exhibit -----------------------------
old = rep(ed1, '!to "scrolling_outpost.prg", cbm', '!cpu 6510\n!to "build/outpost_ed1.prg", cbm')
write_project(REPO / "outpost_ed1", {"src/main.asm": old})
rc, msg, oprg, ovs = build(REPO / "outpost_ed1")
assert rc == 0, msg
OL = labels(ovs)
facts["ed1_code_end"] = f"${OL['old_ptr_b'] + 1:04X}"
mon = BUILD / "mon_ed1.txt"
mon.write_text(f'trace exec {OL["clear_color"]:04x}\ncommand 1 "m 0810 0817"\n', encoding="ascii")
run_vice(BUILD / "ed1.png", cycles=6_000_000, autostart=oprg, moncommands=mon, monlog=BUILD / "mon_ed1.log")
lg = (BUILD / "mon_ed1.log").read_text(encoding="latin-1")
m = re.search(r">C:0810((?:  ?[0-9a-f]{2})+)", lg)
facts["ed1_bytes_at_0810_after_clear"] = " ".join(x.upper() for x in m.group(1).split()[:8]) if m else None
facts["ed1_first_bytes"] = " ".join(f"{b:02X}" for b in oprg.read_bytes()[2 + 0x0F:2 + 0x0F + 8])

# ---- the fixed program ------------------------------------------------------------
src = rep(ed1, '!to "scrolling_outpost.prg", cbm', '!cpu 6510\n!to "build/outpost.prg", cbm')
src = rep(src, "SCREEN_B   = $0800", "SCREEN_B   = $3400        ; first edition: $0800, on top of the program")
src = rep(src, "D018_B = $24", "D018_B = $d4               ; screen $3400, characters $1000 (ROM image)")
src = rep(src, "!byte 0,15,21,20,16,15,19,20", "!byte 32,15,21,20,16,15,19,20   ; 32 = space (the first edition had 0 = @)")
src = rep(src, "JOY2       = $dc00", "!ifdef TEST {\nJOY2       = test_joy\n} else {\nJOY2       = $dc00\n}")
src = rep(src, "@run:\n    jsr read_controls", "@run:\n!ifdef TEST {\n    ldx tick\n    lda script,x\n    sta test_joy\n    inc tick\n}\n    jsr read_controls")
src = rep(src, "hud_text:", """tick:     !byte 0
test_joy: !byte $ff
!ifdef TEST {
script:
    !fill 20, $ff           ; idle
    !fill 200, $f7          ; right
    !fill 36, $ff
}
hud_text:""")
write_project(REPO / "scrolling_outpost", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "scrolling_outpost")
assert rc == 0, msg
L = labels(vs)
facts["code_end"] = f"${L['old_ptr_b'] + 1:04X}"
assert L["old_ptr_b"] < 0x3000
d = REPO / "scrolling_outpost"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/outpost_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/outpost_test.vs"))
assert rc == 0, msg
TL = labels(d / "build/outpost_test.vs")
# camera log: at every main-loop pass, after step_camera
mon2 = BUILD / "mon_cam.txt"
after_step = TL["wait_tick"] - 3            # the JMP @main that follows JSR step_camera
mon2.write_text(f'trace exec {after_step:04x}\ncommand 1 "m {TL["camera_col"]:04x} {TL["fine_x"]:04x}"\n'
                f'trace exec {TL["raster_irq"]:04x}\ncommand 2 "r"\n', encoding="ascii")
run_vice(None, cycles=6_000_000, autostart=d / "build/outpost_test.prg", moncommands=mon2, monlog=BUILD / "mon_cam.log")
cl = (BUILD / "mon_cam.log").read_text(encoding="latin-1").replace(chr(13), "")
cams = [tuple(int(x, 16) for x in mm.split()[:2]) for mm in re.findall(rf">C:{TL['camera_col']:04x}((?:  ?[0-9a-f]{{2}})+)", cl)]
facts["camera"] = [{"col": c, "fine": f} for c, f in cams[18:40]]
lines = [int(x) for x in re.findall(r"^\.;[0-9a-f]{4} (?:[0-9a-f]{2} ){6}[01]{8} +(\d+)", cl, re.M)]
from collections import Counter  # noqa: E402
facts["irq_lines"] = dict(Counter(lines))
# screenshots 24 frames apart while scrolling
stamps = [int(x) for x in re.findall(rf"#1 \(Trace  exec {after_step:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", cl, re.M)]
for k in (40, 64):
    run_vice(BUILD / f"scroll_{k}.png", cycles=stamps[k] + 2000, autostart=d / "build/outpost_test.prg")
side_by_side([BUILD / "scroll_40.png", BUILD / "scroll_64.png"], BUILD / "fig_scroll.png", scale=2)
facts["shot_frames"] = (40, 64)
facts["shot_cams"] = [cams[40], cams[64]]
to_print(BUILD / "ed1.png", BUILD / "fig_ed1.png", scale=3, crop=None)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
