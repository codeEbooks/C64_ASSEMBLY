"""Chapter 20: Front Desk. Both editions run against an emulated 1541 (true drive emulation, a D64
image). Test builds (-DTEST=n) play a script of joystick bytes and keys. The generator prepares disks
with c1541 (good, corrupt, hijacking, too long, too short, missing records; an old file to replace;
a write-protected disk), runs every case on both editions, reads the disks back and takes screenshots."""
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools"))
sys.path.insert(0, str(HERE))
from c64env import ED2, VICE_BIN, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from src20 import ed1_source, ed2_source  # noqa: E402

REPO = ED2 / "repo" / "ch20"
BUILD = ED2 / "build" / "ch20"
BUILD.mkdir(parents=True, exist_ok=True)
C1541 = VICE_BIN / "c1541.exe"
FRAME = 19656
facts = {}
NAMES = {"ed1": "front_desk_ed1", "ed2": "front_desk"}
MSG = ["score accepted", "score not ranked", "data saved", "save error", "data loaded", "record invalidated/rejected",
       "no saved data found"]
STATES = ["MENU", "OPTIONS", "SCORES", "INITIALS", "MESSAGE"]

# ---- build ---------------------------------------------------------------------------------
for ed, src in (("ed1", ed1_source()), ("ed2", ed2_source())):
    d = REPO / NAMES[ed]
    write_project(d, {"src/main.asm": src})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    facts[f"{ed}_size"] = prg.stat().st_size
    for t in (1, 2, 3):
        rc, msg = acme("src/main.asm", None, d, (f"-DTEST={t}", "-o", f"build/test{t}.prg", "-f", "cbm",
                                                "--vicelabels", f"build/test{t}.vs"))
        assert rc == 0 or "Error" not in msg, msg


def L(ed, t):
    return labels(REPO / NAMES[ed] / f"build/test{t}.vs")


# ---- disks -----------------------------------------------------------------------------------
def c1541(*args):
    r = subprocess.run([str(C1541), *map(str, args)], capture_output=True, text=True)
    return r.stdout + r.stderr


BLANK = BUILD / "blank.d64"
if not BLANK.exists():
    c1541("-format", "front desk,20", "d64", BLANK)


def disk(name, files=None):
    p = BUILD / "disks" / f"{name}.d64"
    p.parent.mkdir(exist_ok=True)
    shutil.copy(BLANK, p)
    for dos, data in (files or {}).items():
        tmp = BUILD / "disks" / "upload.bin"
        tmp.write_bytes(data)
        c1541(p, "-write", tmp, dos)
    return p


def read_file(p, dos="frontdesk.dat"):
    out = BUILD / "disks" / "download.bin"
    out.unlink(missing_ok=True)
    c1541(p, "-read", dos, out)
    return out.read_bytes() if out.exists() else None


def directory(p):
    return [l.strip() for l in c1541(p, "-list").splitlines() if l.strip()[:1].isdigit()]


def record(lab, difficulty, sound, controls, scores=(0x05, 0x04, 0x03, 0x02, 0x01), initials=("acbdc", "cmiep", "eotvu")):
    """A record as the program writes it: magic, version, length, payload, XOR checksum."""
    payload = bytes([difficulty, sound, controls]) + bytes(scores) + bytes(5)
    payload += bytes(ord(c) - 96 for c in "".join(initials))    # screen codes of the letters
    body = b"FD20" + bytes([1, len(payload)]) + payload
    ck = 0
    for v in body:
        ck ^= v
    rec = body + bytes([ck])
    assert len(rec) == lab["record_end"] - lab["record_data"], len(rec)
    return lab["record_data"].to_bytes(2, "little") + rec


def decode(data, lab):
    if data is None:
        return None
    rec = data[2:]
    return {"load": f"${int.from_bytes(data[:2], 'little'):04X}", "bytes": len(rec), "magic": rec[:4].decode("latin-1"),
            "difficulty": rec[6], "sound": rec[7], "controls": rec[8], "score_hi": list(rec[9:14]),
            "initials": " ".join(chr(96 + rec[19 + k]) + chr(96 + rec[24 + k]) + chr(96 + rec[29 + k]) for k in range(5))}


# ---- one run ---------------------------------------------------------------------------------
def run(ed, t, dsk, png=None, cycles=24_000_000, ro=False):
    lab = L(ed, t)
    mon = BUILD / "mon.txt"
    mon.write_text(f'trace exec {lab["show_message"]:04x}\n'
                   f'trace exec {lab["set_state"]:04x}\n'
                   f'trace exec {lab["set_state"]:04x}\ncommand 3 "m {lab["difficulty"]:04x} {lab["control_scheme"]:04x}"\n',
                   encoding="ascii")
    ok = run_vice(png, cycles=cycles, autostart=REPO / NAMES[ed] / f"build/test{t}.prg", moncommands=mon,
                  monlog=BUILD / "mon.log", extra=("-attach8ro" if ro else "-attach8rw", "-8", str(dsk)), timeout=600)
    assert ok, (ed, t, dsk)
    lg = (BUILD / "mon.log").read_text(encoding="latin-1").replace(chr(13), "")
    msgs = [(int(a, 16), int(c)) for a, c in
            re.findall(rf"Trace  exec {lab['show_message']:04x}.*\n\.C:\S+ .*- A:(\w\w).* (\d+)$", lg, re.M)]
    sets = [(int(a, 16), int(c)) for a, c in
            re.findall(rf"#2 \(Trace  exec {lab['set_state']:04x}.*\n\.C:\S+ .*- A:(\w\w).* (\d+)$", lg, re.M)]
    opts = [[int(v, 16) for v in m.split()[:3]] for m in re.findall(rf">C:{lab['difficulty']:04x}((?:  ?[0-9a-f]{{2}})+)", lg)]
    return {"msgs": msgs, "sets": sets, "options": opts[-1] if opts else None, "lab": lab}


def shot(ed, t, files, cycle, png, ro=False):
    run(ed, t, disk("shot", files), png=png, cycles=cycle + 2 * FRAME, ro=ro)


DIFF = ["easy", "normal", "hard"]

# ---- load cases: HARD is set in memory first, then the file is loaded --------------------------------
def load_files(ed, case):
    lab = L(ed, 2)
    good = record(lab, 0, 0, 1)
    if case == "good":
        return {"frontdesk.dat": good}
    if case == "corrupt":
        bad = bytearray(good)
        bad[2 + 9] ^= 0x10                       # one bit of the first high score
        return {"frontdesk.dat": bytes(bad)}
    if case == "hijack":                         # the header names the menu text as destination
        text = "  this file chose   " + "  where it went     "
        scr = bytes(0x20 if c == " " else ord(c) - 96 for c in text)
        return {"frontdesk.dat": lab["menu_item_0"].to_bytes(2, "little") + scr}
    if case == "long":
        return {"frontdesk.dat": good + bytes(range(64))}
    if case == "short":
        return {"frontdesk.dat": good[:22]}
    return {}


CASES = ["good", "corrupt", "hijack", "long", "short", "missing"]
loads = []
for case in CASES:
    row = {"case": case}
    for ed in ("ed1", "ed2"):
        r = run(ed, 2, disk(f"load_{case}_{ed}", load_files(ed, case)))
        m = r["msgs"][-1][0] if r["msgs"] else None
        row[ed] = {"message": MSG[m] if m is not None else None, "message_kind": m, "options": r["options"]}
        if case == "hijack":
            row[ed]["sets"] = r["sets"]
        print(case, ed, row[ed])
    loads.append(row)
facts["loads"] = loads

# ---- save cases -------------------------------------------------------------------------------
saves = []
for case in ("fresh", "replace", "protected"):
    row = {"case": case}
    for ed in ("ed1", "ed2"):
        lab = L(ed, 3)
        files = {"frontdesk.dat": record(lab, 0, 0, 1)} if case == "replace" else {}
        p = disk(f"save_{case}_{ed}", files)
        r = run(ed, 3, p, ro=(case == "protected"))
        m = r["msgs"][-1][0] if r["msgs"] else None
        row[ed] = {"message": MSG[m] if m is not None else None, "message_kind": m,
                   "file": decode(read_file(p), lab), "dir": directory(p), "msg_cycle": r["msgs"][-1][1] if r["msgs"] else None}
        print(case, ed, row[ed])
    saves.append(row)
facts["saves"] = saves

# ---- the session (second edition) -----------------------------------------------------------
sp = disk("session")
r = run("ed2", 1, sp, cycles=60_000_000)
facts["session_states"] = [STATES[a] for a, _ in r["sets"] if a < 5]
facts["session_msgs"] = [MSG[a] for a, _ in r["msgs"]]
facts["session_file"] = decode(read_file(sp), r["lab"])
facts["session_final_options"] = r["options"]
sets = r["sets"]
first = lambda st, n=0: [c for a, c in sets if a == st][n]
shot("ed2", 1, {}, first(3) + 22 * FRAME, BUILD / "s_initials.png")      # after A, C, E
shot("ed2", 1, {}, first(2), BUILD / "s_scores.png")
menus = [c for a, c in sets if a == 0]
opts = [c for a, c in sets if a == 1]
# the menu after the second options visit (unsaved changes: '*') and the options after the load
dirty_menu = next(c for c in menus if c > opts[1])
shot("ed2", 1, {}, dirty_menu, BUILD / "s_menu_dirty.png")
shot("ed2", 1, {}, opts[-1], BUILD / "s_options_loaded.png")
side_by_side([BUILD / "s_menu_dirty.png", BUILD / "s_options_loaded.png"], BUILD / "fig_a.png", scale=2)
side_by_side([BUILD / "s_initials.png", BUILD / "s_scores.png"], BUILD / "fig_b.png", scale=2)

# ---- figures of failures ----------------------------------------------------------------------
h1 = next(x for x in loads if x["case"] == "hijack")
msg1 = [c for a, c in h1["ed1"]["sets"] if a == 4][-1]
ed1_menu_after = next(c for a, c in h1["ed1"]["sets"] if a == 0 and c > msg1)   # the menu after the load message
shot("ed1", 2, load_files("ed1", "hijack"), ed1_menu_after, BUILD / "h_ed1.png")
ed2_msg = [c for a, c in h1["ed2"]["sets"] if a == 4][-1]
shot("ed2", 2, load_files("ed2", "hijack"), ed2_msg, BUILD / "h_ed2.png")
side_by_side([BUILD / "h_ed1.png", BUILD / "h_ed2.png"], BUILD / "fig_hijack.png", scale=2)
pr = next(x for x in saves if x["case"] == "protected")
for ed in ("ed1", "ed2"):
    shot(ed, 3, {}, pr[ed]["msg_cycle"], BUILD / f"p_{ed}.png", ro=True)
side_by_side([BUILD / "p_ed1.png", BUILD / "p_ed2.png"], BUILD / "fig_protect.png", scale=2)

for ed in ("ed1", "ed2"):
    lab = L(ed, 1)
    facts[f"{ed}_record"] = {"record_data": f"${lab['record_data']:04X}", "size": lab["record_end"] - lab["record_data"]}
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k not in ("loads", "saves")}, indent=1))
