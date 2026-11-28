"""Chapter 16: Room Ledger. The first edition never drew its first room: read_source returned the Z flag
of its pointer increment instead of the byte it read, so every map failed validation. This edition fixes
it, walks the player through the three rooms with a scripted joystick and photographs each room."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch16"
BUILD = ED2 / "build" / "ch16"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch16_room_ledger/room_ledger.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


# ---- the first edition, as printed -------------------------------------------------
old = rep(ed1, '!to "room_ledger.prg", cbm', '!cpu 6510\n!to "build/ledger_ed1.prg", cbm')
write_project(REPO / "ledger_ed1", {"src/main.asm": old})
rc, msg, oprg, ovs = build(REPO / "ledger_ed1")
assert rc == 0, msg
OL = labels(ovs)
mon = BUILD / "mon_ed1.txt"
mon.write_text(f'trace exec {OL["show_load_error"]:04x}\ncommand 1 "m {OL["load_error"]:04x} {OL["load_error"]:04x}"\n'
               f'trace exec {OL["commit_room"]:04x}\n', encoding="ascii")
run_vice(BUILD / "ed1.png", cycles=6_000_000, autostart=oprg, moncommands=mon, monlog=BUILD / "mon_ed1.log")
lg = (BUILD / "mon_ed1.log").read_text(encoding="latin-1")
m = re.search(rf">C:{OL['load_error']:04x}  ([0-9a-f]{{2}})", lg)
facts["ed1_load_error"] = int(m.group(1), 16) if m else None
facts["ed1_commits"] = lg.count(f"Trace  exec {OL['commit_room']:04x}")

# ---- the fixed program --------------------------------------------------------------
src = rep(ed1, '!to "room_ledger.prg", cbm', '!cpu 6510\n!to "build/room_ledger.prg", cbm')
src = rep(src, """read_source:
    ldy #0
    lda (zp_src),y
    inc zp_src
    bne @done
    inc zp_src+1
@done:
    rts""", """read_source:
    ldy #0
    lda (zp_src),y
    inc zp_src
    bne @done
    inc zp_src+1
@done:
    cmp #0                  ; the callers test Z: make it describe the byte read,
    rts                     ; not the pointer increment (first-edition bug)""")
src = rep(src, "JOY2         = $dc00", "!ifdef TEST {\nJOY2         = test_joy\n} else {\nJOY2         = $dc00\n}")
src = rep(src, "    jsr snapshot_input\n", "!ifdef TEST {\n    ldx tick\n    lda script,x\n    sta test_joy\n    inc tick\n}\n    jsr snapshot_input\n")
src = rep(src, "map_current_lo:   !byte 0", """tick:             !byte 0
test_joy:         !byte $ff
!ifdef TEST {
script:
    !fill 20, $ff
    !fill 236, $f7          ; hold right
}
map_current_lo:   !byte 0""")
write_project(REPO / "room_ledger", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "room_ledger")
assert rc == 0, msg
d = REPO / "room_ledger"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/ledger_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/ledger_test.vs"))
assert rc == 0, msg
TL = labels(d / "build/ledger_test.vs")
mon2 = BUILD / "mon_rooms.txt"
mon2.write_text(f'trace exec {TL["render_status"]:04x}\n'
                f'command 1 "m {TL["current_room"]:04x} {TL["current_room"]:04x}"\n'
                f'trace exec {TL["render_status"]:04x}\n'
                f'command 2 "m {TL["progress_flags"]:04x} {TL["progress_flags"]:04x}"\n', encoding="ascii")
run_vice(None, cycles=9_000_000, autostart=d / "build/ledger_test.prg", moncommands=mon2, monlog=BUILD / "mon_rooms.log")
rl = (BUILD / "mon_rooms.log").read_text(encoding="latin-1").replace(chr(13), "")
stamps = [int(x) for x in re.findall(rf"#1 \(Trace  exec {TL['render_status']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", rl, re.M)]
rooms = [int(x, 16) for x in re.findall(rf">C:{TL['current_room']:04x}  ([0-9a-f]{{2}})", rl)]
flags = [int(x, 16) for x in re.findall(rf">C:{TL['progress_flags']:04x}  ([0-9a-f]{{2}})", rl)]
facts["renders"] = [{"room": r, "flags": f"%{f:02b}"} for r, f in zip(rooms, flags)]
first_in = {}
for i, r in enumerate(rooms):
    first_in.setdefault(r, i)
for r, i in first_in.items():
    run_vice(BUILD / f"room{r}.png", cycles=stamps[i] + 30000, autostart=d / "build/ledger_test.prg")
side_by_side([BUILD / "room0.png", BUILD / "room1.png"], BUILD / "fig_rooms01.png", scale=2)
if 2 in first_in:
    side_by_side([BUILD / "room2.png", BUILD / "ed1.png"], BUILD / "fig_room2_ed1.png", scale=2, crop=None)
facts["size"] = prg.stat().st_size
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
