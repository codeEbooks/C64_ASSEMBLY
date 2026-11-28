"""Chapter 22: Subpixel Pilot. The 8.8 fixed-point program of the first edition is correct; this
edition derives its velocity table from the formula at assembly time (ACME's cos/sin) instead of
typing 64 bytes, proves the bytes identical, and checks every frame of a scripted flight against
an independent Python model of the same 8.8 arithmetic."""
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from testfeed import DOWN, FIRE, IDLE, LEFT, RIGHT, UP, events, feed, monitor_file  # noqa: E402

REPO = ED2 / "repo" / "ch22"
BUILD = ED2 / "build" / "ch22"
BUILD.mkdir(parents=True, exist_ok=True)
ED1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch22_subpixel_pilot/subpixel_pilot.asm").read_text(encoding="utf-8")
facts = {}
SCRIPT = [(10, IDLE), (1, UP), (64, IDLE), (1, RIGHT), (80, IDLE), (1, RIGHT), (1, IDLE), (1, RIGHT), (80, IDLE),
          (1, FIRE), (60, IDLE), (1, LEFT), (1, IDLE), (1, LEFT), (1, IDLE), (1, LEFT), (1, IDLE), (1, LEFT),
          (1, IDLE), (1, LEFT), (1, IDLE), (1, LEFT), (60, IDLE), (1, DOWN), (20, IDLE)]


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


def cut(s, start, end, new):
    i = s.index(start)
    j = s.index(end, i)
    return s[:i] + new + s[j:]


def add_test(s, name):
    s = rep(s, '!to "subpixel_pilot.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    s = rep(s, "JOY2        = $dc00", "!ifdef TEST {\nJOY2        = test_joy\n} else {\nJOY2        = $dc00\n}")
    s = rep(s, "main_loop:\n    jsr wait_frame\n", "main_loop:\n    jsr wait_frame\n!ifdef TEST {\n    jsr test_feed\n}\n")
    s = rep(s, "x_lo:          !byte 0", feed(SCRIPT) + "x_lo:          !byte 0")
    return s


TABLES = """; 16 headings, 22.5 degrees apart, speed 0.5 cell per frame in 8.8 fixed point.
; Computed from the formula when the program is assembled: round(128 * cos(angle)), round(128 * sin(angle)).
; ACME's int() truncates, so the value is shifted into positive numbers (+128.5) before it, and back after.
HEADINGS = 16
PI = 3.14159265358979
vx_lo_table:
    !for k, 0, HEADINGS-1 { !byte <(int(128 * cos(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }
vx_hi_table:
    !for k, 0, HEADINGS-1 { !byte >(int(128 * cos(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }
vy_lo_table:
    !for k, 0, HEADINGS-1 { !byte <(int(128 * sin(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }
vy_hi_table:
    !for k, 0, HEADINGS-1 { !byte >(int(128 * sin(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }

"""

ed1_src = add_test(ED1, "subpixel_pilot_ed1")
ed2_src = add_test(cut(ED1, "vx_lo_table:", "row_lo:", TABLES), "subpixel_pilot")
NAMES = {"ed1": "subpixel_pilot_ed1", "ed2": "subpixel_pilot"}
prgs = {}
for ed, src in (("ed1", ed1_src), ("ed2", ed2_src)):
    d = REPO / NAMES[ed]
    write_project(d, {"src/main.asm": src})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    facts[f"{ed}_size"] = prg.stat().st_size
    rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
    assert "Error" not in msg, msg
    prgs[ed] = prg


def table_bytes(ed):
    lab = labels(REPO / NAMES[ed] / "build" / f"{NAMES[ed]}.vs")
    data = prgs[ed].read_bytes()
    base = int.from_bytes(data[:2], "little")
    a = lab["vx_lo_table"] - base + 2
    return list(data[a:a + 64])


t1, t2 = table_bytes("ed1"), table_bytes("ed2")
facts["tables_identical"] = t1 == t2
facts["ed1_table_vs_python"] = []
for k in range(16):
    vx = round(128 * math.cos(k * 2 * math.pi / 16))
    vy = round(128 * math.sin(k * 2 * math.pi / 16))
    got_x = t1[k] | t1[16 + k] << 8
    got_y = t1[32 + k] | t1[48 + k] << 8
    facts["ed1_table_vs_python"].append([k, vx & 0xFFFF == got_x, vy & 0xFFFF == got_y])
facts["table_rows"] = [[k, f"${t1[16 + k]:02X}{t1[k]:02X}", f"${t1[48 + k]:02X}{t1[32 + k]:02X}",
                        round(0.5 * math.cos(k * math.pi / 8), 4), round(0.5 * math.sin(k * math.pi / 8), 4)]
                       for k in range(16)]
print("tables identical:", facts["tables_identical"], all(a and b for _, a, b in facts["ed1_table_vs_python"]))

# ---- the flight, logged once per frame -------------------------------------------------------
lab = labels(REPO / "subpixel_pilot/build/test.vs")
mon = BUILD / "mon.txt"
monitor_file(mon, [(lab["publish_state"], f"m {lab['x_lo']:04x} {lab['moving']:04x}")])
run_vice(None, cycles=14_000_000, autostart=REPO / "subpixel_pilot/build/test.prg", moncommands=mon,
         monlog=BUILD / "mon.log", timeout=300)
ev = events((BUILD / "mon.log").read_text(encoding="latin-1"), {1: "state"})
log = [e["mem"][:11] for e in ev]
facts["frames_logged"] = len(log)


# ---- an independent model: the same rules in Python integers --------------------------------------
def model(script, frames):
    seq = []
    for n, v in script:
        seq += [v] * n
    seq += [IDLE] * (frames - len(seq))
    x, y = 20 * 256, 12 * 256
    heading, fast, moving, vx, vy, prev = 0, 0, 0, 0, 0, 0
    out = []

    def vel():
        c = round(128 * math.cos(heading * math.pi / 8))
        s = round(128 * math.sin(heading * math.pi / 8))
        return (c * 2, s * 2) if fast else (c, s)
    for v in seq[:frames]:
        now = ~v & 0x1F
        edges = now & ~prev & 0x1F
        prev = now
        if edges & 4:
            heading = (heading - 1) & 15
            if moving:
                vx, vy = vel()
        if edges & 8:
            heading = (heading + 1) & 15
            if moving:
                vx, vy = vel()
        if edges & 1:
            moving = 1
            vx, vy = vel()
        if edges & 2:
            moving, vx, vy = 0, 0, 0
        if edges & 16:
            fast ^= 1
            if moving:
                vx, vy = vel()
        x = (x + vx) & 0xFFFF
        y = (y + vy) & 0xFFFF
        xh = x >> 8
        if xh >= 128:
            x = ((xh + 40) & 255) << 8 | (x & 255)
        elif xh >= 40:
            x = ((xh - 40) & 255) << 8 | (x & 255)
        yh = y >> 8
        if yh >= 128 or yh < 4:
            y = ((yh + 20) & 255) << 8 | (y & 255)
        elif yh >= 24:
            y = ((yh - 20) & 255) << 8 | (y & 255)
        out.append([x & 255, x >> 8, y & 255, y >> 8, vx & 255, (vx >> 8) & 255, vy & 255, (vy >> 8) & 255,
                    heading, fast, moving])
    return out


# the program's first publish_state comes after its first frame; align on the frames
m = model(SCRIPT, len(log))
mism = [i for i, (a, b) in enumerate(zip(log, m)) if a != b]
facts["model_mismatches"] = len(mism)
facts["first_mismatch"] = mism[:3]
print("frames", len(log), "mismatches", len(mism))
# path for the figure: x and y in cells, with fractions
path = [((r[1] + r[0] / 256), (r[3] + r[2] / 256), r[8], r[9]) for r in log]
facts["path_sample"] = path[::40]
(BUILD / "path.json").write_text(json.dumps(path), encoding="utf-8")


# ---- figure: the logged path at 1/256-cell resolution, over the character grid -----------------
def path_figure(png, seg):
    """The logged positions of one stretch of flight, drawn at 1/256-cell resolution over the
    character grid; the cells where the pilot character was drawn are shaded."""
    from PIL import Image, ImageDraw
    S = 40                     # pixels per cell
    x0, x1 = int(min(p[0] for p in seg)), int(max(p[0] for p in seg)) + 1
    y0, y1 = int(min(p[1] for p in seg)), int(max(p[1] for p in seg)) + 1
    W, H = (x1 - x0) * S, (y1 - y0) * S
    img = Image.new("L", (W + 1, H + 1), 255)
    d = ImageDraw.Draw(img)
    for cx, cy in {(int(x), int(y)) for x, y, *_ in seg}:
        d.rectangle([(cx - x0) * S, (cy - y0) * S, (cx - x0 + 1) * S, (cy - y0 + 1) * S], fill=215)
    for cx in range(x0, x1 + 1):
        d.line([((cx - x0) * S, 0), ((cx - x0) * S, H)], fill=150)
    for cy in range(y0, y1 + 1):
        d.line([(0, (cy - y0) * S), (W, (cy - y0) * S)], fill=150)
    pts = [((x - x0) * S, (y - y0) * S) for x, y, *_ in seg]
    d.line(pts, fill=0, width=1)
    for px, py in pts:
        d.ellipse([px - 3, py - 3, px + 3, py + 3], fill=0)
    img.save(png)


seg1 = [p for p in path if p[2] == 1][:24]
facts["fig_segment"] = {"heading": 1, "frames": len(seg1), "start": seg1[0][:2], "end": seg1[-1][:2]}
path_figure(BUILD / "fig_path.png", seg1)
# screenshots: moving at heading 3, slow and fast
seq_frames = [70 + 30, 70 + 80 + 3 + 40, 70 + 80 + 83 + 30]
frame_ev = [e["cycle"] for e in ev]
for k, fr in enumerate(seq_frames):
    run_vice(BUILD / f"shot{k}.png", cycles=frame_ev[fr] + 3000, autostart=REPO / "subpixel_pilot/build/test.prg")
side_by_side([BUILD / "shot1.png", BUILD / "shot2.png"], BUILD / "fig_shots.png", scale=2)
facts["shot_frames"] = seq_frames
facts["shot_states"] = [log[f] for f in seq_frames]
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k not in ("table_rows", "ed1_table_vs_python", "path_sample")}, indent=1))
