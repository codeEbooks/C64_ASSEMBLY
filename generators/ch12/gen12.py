"""Chapter 12: Multiplex Convoy. Scripted fire toggles the overload policy; VICE measures on which
raster lines each batch load starts and ends; a split placed too early cuts the sprites."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch12"
BUILD = ED2 / "build" / "ch12"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch12_multiplex_convoy/multiplex_convoy.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


def report_addrs(report, text):
    """Addresses of report lines whose source contains `text`."""
    out = []
    for l in Path(report).read_text(encoding="latin-1").splitlines():
        m = re.match(r"\s*\d+\s+([0-9a-f]{4}) [0-9a-f]+\s+(.*)$", l)
        if m and text in m.group(2):
            out.append(int(m.group(1), 16))
    return out


src = rep(ed1, '!to "multiplex_convoy.prg", cbm', '!cpu 6510\n!to "build/convoy.prg", cbm')
src = rep(src, "JOY2        = $dc00", "!ifdef TEST {\nJOY2        = test_joy\n} else {\nJOY2        = $dc00\n}")
src = rep(src, "@run:\n    jsr read_controls", "@run:\n!ifdef TEST {\n    ldx tick\n    lda script,x\n    sta test_joy\n    inc tick\n}\n    jsr read_controls")
src = rep(src, "schedule_a: !fill S_SIZE,0", """tick:     !byte 0
test_joy: !byte $ff
!ifdef TEST {
script:
    !fill 100, $ff
    !fill 3, $ef            ; fire: switch to raw Y order
    !fill 153, $ff
}
schedule_a: !fill S_SIZE,0""")
write_project(REPO / "multiplex_convoy", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "multiplex_convoy")
assert rc == 0, msg
d = REPO / "multiplex_convoy"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/convoy_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/convoy_test.vs", "--report", "build/convoy_test.report"))
assert rc == 0, msg
TL = labels(d / "build/convoy_test.vs")
after = report_addrs(d / "build/convoy_test.report", "jsr load_batch")
assert len(after) == 2, after
mon = BUILD / "mon_batches.txt"
mon.write_text(f'trace exec {TL["load_batch"]:04x}\ncommand 1 "r"\n'
               f'trace exec {after[0] + 3:04x}\ncommand 2 "r"\n'
               f'trace exec {after[1] + 3:04x}\ncommand 3 "r"\n', encoding="ascii")
run_vice(None, cycles=5_000_000, autostart=d / "build/convoy_test.prg", moncommands=mon, monlog=BUILD / "mon_batches.log")
log = (BUILD / "mon_batches.log").read_text(encoding="latin-1").replace(chr(13), "")
ev = re.findall(r"#(\d) \(Trace  exec [0-9a-f]{4}\).*?\n.*?\n.*?\n.*?\n\.;[0-9a-f]{4} (?:[0-9a-f]{2} ){6}[01]{8} +(\d+) +(\d+) +(\d+)", log)
rows = []
cur = None
for cp, lin, cyc, sw in ev:
    if cp == "1":
        cur = {"start_line": int(lin), "start": int(sw)}
    elif cur:
        cur.update(end_line=int(lin), cycles=int(sw) - cur["start"], batch="top" if cp == "2" else "middle")
        rows.append(cur)
        cur = None
top = [r for r in rows if r["batch"] == "top"][5:]
mid = [r for r in rows if r["batch"] == "middle"][5:]
facts["top"] = {"start": sorted(set(r["start_line"] for r in top)), "end": sorted(set(r["end_line"] for r in top)),
                "cycles": sorted(set(r["cycles"] for r in top))}
facts["middle"] = {"start": sorted(set(r["start_line"] for r in mid)), "end": sorted(set(r["end_line"] for r in mid)),
                   "cycles": sorted(set(r["cycles"] for r in mid))}
facts["batch1_first_y"] = 160
facts["batch0_last_line"] = 116 + 20
# frames of the main loop, for screenshots before and after the fire press
mon2 = BUILD / "mon_main.txt"
mon2.write_text(f'trace exec {TL["read_controls"]:04x}\n', encoding="ascii")
run_vice(None, cycles=8_000_000, autostart=d / "build/convoy_test.prg", moncommands=mon2, monlog=BUILD / "mon_main.log")
ml = (BUILD / "mon_main.log").read_text(encoding="latin-1").replace(chr(13), "")
st = [int(x) for x in re.findall(rf"Trace  exec {TL['read_controls']:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", ml, re.M)]
for k in (60, 140):
    run_vice(BUILD / f"convoy_{k}.png", cycles=st[k] + 9000, autostart=d / "build/convoy_test.prg")
side_by_side([BUILD / "convoy_60.png", BUILD / "convoy_140.png"], BUILD / "fig_policy.png", scale=2)

# a split placed too early: batch 1 is loaded while batch 0 is still being drawn
early = rep(src.replace("build/convoy.prg", "build/early.prg"), "MID_LINE    = 144", "MID_LINE    = 100         ; BUG: batch 0 is drawn until line 136")
write_project(REPO / "early_split", {"src/main.asm": early})
e = REPO / "early_split"
(e / "build").mkdir(exist_ok=True)
rc, msg = acme("src/main.asm", None, e, ("-DTEST=1", "-o", "build/early_test.prg", "-f", "cbm"))
assert rc == 0, msg
run_vice(BUILD / "early.png", cycles=st[60] + 9000, autostart=e / "build/early_test.prg")
side_by_side([BUILD / "convoy_60.png", BUILD / "early.png"], BUILD / "fig_early.png", scale=2)
facts["size"] = prg.stat().st_size
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
