"""Chapter 25: Scene Ferry. A resident program loads 256-byte scene files from a 1541 disk into a
staging page, validates them (length, status, magic, version, id, checksum) and only then copies
them into the live page. Both editions run on an emulated 1541 (true drive) with disks prepared by
c1541: good scenes, a missing file, a corrupt one, a wrong id, a wrong version, a short and a long file."""
import json
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, VICE_BIN, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from testfeed import FIRE, IDLE, LEFT, RIGHT, events, feed, monitor_file  # noqa: E402

REPO = ED2 / "repo" / "ch25"
BUILD = ED2 / "build" / "ch25"
BUILD.mkdir(parents=True, exist_ok=True)
SRCDIR = ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch25_scene_ferry"
FERRY = (SRCDIR / "scene_ferry.asm").read_text(encoding="utf-8")
SCN = {k: (SRCDIR / f"scene_{k}.asm").read_text(encoding="utf-8") for k in "ab"}
C1541 = VICE_BIN / "c1541.exe"
facts = {}
press = lambda v: [(1, v), (40, IDLE)]  # noqa: E731
SCRIPT = [(40, IDLE)] + press(RIGHT) + press(FIRE) + press(LEFT) + press(RIGHT) + [(40, IDLE)]


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


def c1541(*args):
    r = subprocess.run([str(C1541), *map(str, args)], capture_output=True, text=True)
    return r.stdout + r.stderr


def lower_scr(s):
    out = []
    for l in s.splitlines():
        if l.strip().startswith("!scr"):
            q = l.index('"')
            l = l[:q] + l[q:].lower()
        out.append(l)
    return "\n".join(out) + "\n"


def add_test(s, name):
    s = rep(s, '!to "scene_ferry.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    s = rep(s, "JOY2         = $dc00", "!ifdef TEST {\nJOY2         = test_joy\n} else {\nJOY2         = $dc00\n}")
    s = rep(s, "main_loop:\n    jsr wait_frame\n", "main_loop:\n    jsr wait_frame\n!ifdef TEST {\n    jsr test_feed\n}\n")
    s = rep(s, "filename_ptr:    !word 0", feed(SCRIPT) + "filename_ptr:    !word 0")
    return s


def payload_bytes(prg):
    return prg.read_bytes()[2:]


# ---- scene payloads ---------------------------------------------------------------------------------
NAMES = {"ed1": "scene_ferry_ed1", "ed2": "scene_ferry"}
scenes = {}
def put(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


for dd in ("scenes_ed1", "scenes"):
    write_project(REPO / dd, {})
    (REPO / dd / "build").mkdir(parents=True, exist_ok=True)
for k, src in SCN.items():
    # first edition, as printed
    d = REPO / "scenes_ed1"
    put(d / f"src/scene_{k}.asm", rep(src, f'!to "scene_{k}.prg", cbm', f'!to "build/scene_{k}.prg", cbm'))
    rc, msg = acme(f"src/scene_{k}.asm", None, d)
    assert rc == 0, msg
    scenes[("ed1", k)] = d / f"build/scene_{k}.prg"
    # second edition: lower-case text, checksum computed from the assembled payload
    s2 = lower_scr(rep(src, f'!to "scene_{k}.prg", cbm', f'!to "build/scene{k}.prg", cbm'))
    old = "$11" if k == "a" else "$27"
    s2 = rep(s2, f"!byte 1,{1 if k == 'a' else 2},{old},0",
             f"!byte 1,{1 if k == 'a' else 2},CHECKSUM,0   ; version, id, XOR of bytes 8-255, reserved\n"
             f"!source \"src/scene{k}_sum.asm\"")
    d2 = REPO / "scenes"
    put(d2 / f"src/scene{k}.asm", s2)
    put(d2 / f"src/scene{k}_sum.asm", "CHECKSUM = 0\n")
    rc, msg = acme(f"src/scene{k}.asm", None, d2)
    assert rc == 0, msg
    x = 0
    for v in payload_bytes(d2 / f"build/scene{k}.prg")[8:]:
        x ^= v
    put(d2 / f"src/scene{k}_sum.asm", f"; written by ch25/gen25.py: XOR of payload bytes 8-255\nCHECKSUM = ${x:02x}\n")
    rc, msg = acme(f"src/scene{k}.asm", None, d2)
    assert rc == 0, msg
    scenes[("ed2", k)] = d2 / f"build/scene{k}.prg"
for (ed, k), p in scenes.items():
    pb = payload_bytes(p)
    x = 0
    for v in pb[8:]:
        x ^= v
    facts[f"{ed}_{k}"] = {"size": len(pb), "header_sum": f"${pb[6]:02X}", "real_sum": f"${x:02X}"}
print({k: v for k, v in facts.items()})

# ---- the resident program ---------------------------------------------------------------------------
e2 = lower_scr(FERRY)
e2 = rep(e2, 'name_scene_a: !pet "SCENE_A"', 'name_scene_a: !pet "scenea"   ; lower case in !pet = the normal capitals on disk')
e2 = rep(e2, 'name_scene_b: !pet "SCENE_B"', 'name_scene_b: !pet "sceneb"')
e2 = rep(e2, 'name_missing: !pet "MISSING"', 'name_missing: !pet "missing"')
e2 = rep(e2, """    jsr READST
    beq @ok
    sta error_code""", """    jsr READST
    and #%10111111          ; bit 6 is end of file: normal at the end of a LOAD
    beq @ok
    sta error_code""")
e2 = rep(e2, "* = LIVE_WINDOW\n    !fill PAYLOAD_SIZE,0\n* = STAGE_WINDOW\n    !fill PAYLOAD_SIZE,0",
         "; LIVE_WINDOW and STAGE_WINDOW are reserved by the memory map above, not stored in the PRG:\n"
         "; filling them here would pad the file from $0801 all the way to $C1FF.")
for ed, src in (("ed1", FERRY), ("ed2", e2)):
    d = REPO / NAMES[ed]
    write_project(d, {"src/main.asm": add_test(src, NAMES[ed])})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
    assert "Error" not in msg, msg
    facts[f"{ed}_size"] = prg.stat().st_size
ed1_names = bytes(payload_bytes(REPO / NAMES["ed1"] / f"build/{NAMES['ed1']}.prg"))
lab1 = labels(REPO / NAMES["ed1"] / f"build/{NAMES['ed1']}.vs")
a = lab1["name_scene_a"] - 0x0801
facts["ed1_name_bytes"] = " ".join(f"{v:02X}" for v in ed1_names[a:a + 7])

# ---- disks -------------------------------------------------------------------------------------------
BLANK = BUILD / "blank.d64"
if not BLANK.exists():
    c1541("-format", "scene ferry,25", "d64", BLANK)


def disk(name, files):
    p = BUILD / "disks" / f"{name}.d64"
    p.parent.mkdir(exist_ok=True)
    shutil.copy(BLANK, p)
    for dos, data in files.items():
        t = BUILD / "disks" / "upload.bin"
        t.write_bytes(data)
        c1541(p, "-write", t, dos)
    return p


def raw(ed, k):
    return scenes[(ed, k)].read_bytes()


def variant(ed, case):
    a, b = raw(ed, "a"), raw(ed, "b")
    if case == "good":
        return {"scenea": a, "sceneb": b}
    if case == "corrupt":
        bb = bytearray(b)
        bb[2 + 100] ^= 0x01
        return {"scenea": a, "sceneb": bytes(bb)}
    if case == "wrong_id":
        return {"scenea": a, "sceneb": a}
    if case == "version":
        bb = bytearray(b)
        bb[2 + 4] = 2
        return {"scenea": a, "sceneb": bytes(bb)}
    if case == "short":
        return {"scenea": a, "sceneb": b[:2 + 200]}
    if case == "long":
        return {"scenea": a, "sceneb": b + bytes([0xEE] * 300)}
    if case == "underscore":            # the first edition's names, as a reader would type them for c1541
        return {"scene_a": a, "scene_b": b}
    raise ValueError(case)


def run(ed, case, png=None, cycles=None):
    d = REPO / NAMES[ed]
    lb = labels(d / "build/test.vs")
    monitor_file(BUILD / "mon.txt", [(lb["update_status"],
                                      f"m {lb['active_scene']:04x} {lb['failure_count']:04x}"),
                                     (lb["update_status"], "m c000 c0ff"), (lb["update_status"], "m c200 c20f")])
    dk = disk(f"{case}_{ed}", variant(ed, case))
    run_vice(png, cycles=cycles or 40_000_000, autostart=d / "build/test.prg", moncommands=BUILD / "mon.txt",
             monlog=BUILD / "mon.log", extra=("-8", str(dk)), timeout=600)
    ev = events((BUILD / "mon.log").read_text(encoding="latin-1"), {1: "state", 2: "live", 3: "beyond"})
    st = [e for e in ev if e["name"] == "state"]
    lv = [e for e in ev if e["name"] == "live"]
    by = [e for e in ev if e["name"] == "beyond"]
    out = []
    for s, l, b in zip(st, lv, by):
        m = s["mem"]
        live = l["mem"][:256]
        x = 0
        for v in live[8:]:
            x ^= v
        out.append({"active": m[0], "requested": m[1], "error": f"${m[2]:02X}", "ok": m[4], "fail": m[5],
                    "live_id": live[5], "live_sum": f"${x:02X}", "beyond": b["mem"][:4], "cycle": s["cycle"]})
    return out


REQ = ["A", "B", "missing", "A", "B"]
CASES = ["good", "corrupt", "wrong_id", "version", "short", "long"]
results = {}
for ed in ("ed1", "ed2"):
    for case in CASES + (["underscore"] if ed == "ed1" else []):
        r = run(ed, case)
        results[f"{ed}_{case}"] = r
        print(ed, case, [(q, x["error"], x["active"], x["ok"], x["fail"]) for q, x in zip(REQ, r)])
facts["results"] = {k: [{kk: vv for kk, vv in x.items() if kk != "cycle"} for x in v] for k, v in results.items()}

# ---- screenshots ----------------------------------------------------------------------------------------
shots = {}
for ed, case, i, name in (("ed1", "good", 1, "ed1_b"), ("ed2", "good", 1, "ed2_b"), ("ed2", "good", 2, "ed2_missing"),
                           ("ed2", "corrupt", 1, "ed2_corrupt")):
    c = results[f"{ed}_{case}"][i]["cycle"] + 40000
    run(ed, case, png=BUILD / f"{name}.png", cycles=c)
side_by_side([BUILD / "ed1_b.png", BUILD / "ed2_b.png"], BUILD / "fig_ed1.png", scale=2)
side_by_side([BUILD / "ed2_missing.png", BUILD / "ed2_corrupt.png"], BUILD / "fig_fail.png", scale=2)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k != "results"}, indent=1))
