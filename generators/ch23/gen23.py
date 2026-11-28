"""Chapter 23: Sector Pool. A fixed pool of 24 objects and a 5x5 uniform grid as broad phase.
The test build plays a script (fill the pool past capacity, switch to dense spawning, remove,
refill). VICE logs the whole pool, the grid and the counters every frame; a Python model replays
the same rules, and a brute-force check over all pairs proves that the grid never missed a hit."""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from testfeed import FIRE, IDLE, LEFT, RIGHT, events, feed, monitor_file  # noqa: E402

REPO = ED2 / "repo" / "ch23"
BUILD = ED2 / "build" / "ch23"
BUILD.mkdir(parents=True, exist_ok=True)
ED1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch23_sector_pool/sector_pool.asm").read_text(encoding="utf-8")
facts = {}
press = lambda v, n: [(1, v), (1, IDLE)] * n  # noqa: E731
SCRIPT = ([(20, IDLE)] + press(FIRE, 18) + [(60, IDLE)] + press(LEFT, 16) + [(20, IDLE), (1, RIGHT), (1, IDLE)]
          + press(FIRE, 16) + [(80, IDLE)] + press(FIRE, 4) + [(80, IDLE)])


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


def make(name, fix):
    s = ED1
    s = rep(s, '!to "sector_pool.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    s = rep(s, "JOY2         = $dc00", "!ifdef TEST {\nJOY2         = test_joy\n} else {\nJOY2         = $dc00\n}")
    if fix:   # draw first, in the border, then think: the beam never sees a half-drawn field
        s = rep(s, """    jsr wait_frame
    jsr snapshot_input
    jsr apply_controls
    jsr update_active
    jsr rebuild_grid
    jsr scan_pairs
    jsr render_objects
    jsr publish_hud
""", """    jsr wait_frame
!ifdef TEST {
    jsr test_feed
}
    jsr render_objects      ; first: draw last frame's world while the beam is in the border
!ifdef TEST {
render_done:
}
    jsr snapshot_input
    jsr apply_controls
    jsr update_active
    jsr rebuild_grid
    jsr scan_pairs
    jsr publish_hud
""")
    else:
        s = rep(s, "main_loop:\n    jsr wait_frame\n", "main_loop:\n    jsr wait_frame\n!ifdef TEST {\n    jsr test_feed\n}\n")
        s = rep(s, "    jsr render_objects\n    jsr publish_hud\n",
                "    jsr render_objects\n!ifdef TEST {\nrender_done:\n}\n    jsr publish_hud\n")
    s = rep(s, "row_cell_base:", feed(SCRIPT) + "row_cell_base:")
    d = REPO / name
    write_project(d, {"src/main.asm": s})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
    assert "Error" not in msg, msg
    return d, prg


d1, _ = make("sector_pool_ed1", False)
d, prg = make("sector_pool", True)
facts["size"] = prg.stat().st_size
# where is the beam when the drawing is finished?
for ed, dd in (("ed1", d1), ("ed2", d)):
    lb = labels(dd / "build/test.vs")
    monitor_file(BUILD / "mon_r.txt", [(lb["render_done"], "r")])
    run_vice(None, cycles=16_000_000, autostart=dd / "build/test.prg", moncommands=BUILD / "mon_r.txt",
             monlog=BUILD / f"mon_r_{ed}.log", timeout=400)
    lines = [e["line"] for e in events((BUILD / f"mon_r_{ed}.log").read_text(encoding="latin-1"), {1: "done"})]
    facts[f"{ed}_render_done_line"] = [min(lines), max(lines)]
lab = labels(d / "build/test.vs")
mon = BUILD / "mon.txt"
monitor_file(mon, [(lab["rebuild_grid"], None), (lab["render_objects"], None),
                   (lab["publish_hud"], f"m {lab['object_active']:04x} {lab['dense_mode']:04x}")])
run_vice(None, cycles=16_000_000, autostart=d / "build/test.prg", moncommands=mon, monlog=BUILD / "mon.log", timeout=400)
ev = events((BUILD / "mon.log").read_text(encoding="latin-1"), {1: "grid", 2: "render", 3: "state"})
C = 24
frames = []
for k, e in enumerate(ev):
    if e["name"] != "state" or k < 1 or ev[k - 1]["name"] != "grid":
        continue
    m = e["mem"]
    st = {"active": m[0:C], "x": m[C:2 * C], "y": m[2 * C:3 * C], "dx": m[3 * C:4 * C], "next": m[4 * C:5 * C],
          "head": m[5 * C:5 * C + 25]}
    t = m[5 * C + 25:]
    st.update(n=t[0], pairs=t[1] | t[2] << 8, hits=t[3], rejected=t[4], dense=t[5],
              cycles=e["cycle"] - ev[k - 1]["cycle"])   # rebuild_grid + scan_pairs
    frames.append(st)
facts["frames"] = len(frames)


# ---- the model --------------------------------------------------------------------------------
def model(script, nframes):
    seq = []
    for n, v in script:
        seq += [v] * n
    seq += [IDLE] * nframes
    act, x, y, dx = [0] * C, [0] * C, [0] * C, [0] * C
    st = {"seed": 0, "n": 0, "rej": 0, "dense": 0}

    def spawn():
        try:
            i = act.index(0)
        except ValueError:
            st["rej"] = (st["rej"] + 1) & 255
            return
        act[i] = 1
        st["n"] += 1
        sd = st["seed"]
        x[i] = (sd & 7) + 1
        if not st["dense"]:
            x[i] = (((sd << 1) + 3) & 0x1F) + 4
        y[i] = ((sd >> 1) & 15) + 5
        dx[i] = 0xFF if i & 1 else 1
        st["seed"] = (sd + 1) & 255
    while st["n"] != 8:
        spawn()
    out, prev = [], 0
    for v in seq[:nframes]:
        now = ~v & 0x1F
        edges = now & ~prev
        prev = now
        if edges & 16:
            spawn()
        if edges & 4:
            for i in range(C - 1, -1, -1):
                if act[i]:
                    act[i] = 0
                    st["n"] -= 1
                    break
        if edges & 8:
            st["dense"] ^= 1
        for i in range(C):
            if act[i]:
                x[i] = (x[i] + dx[i]) & 255
                if not (1 <= x[i] < 39):
                    dx[i] = (-dx[i]) & 255
                    x[i] = (x[i] + dx[i]) & 255
        cells = {}
        for i in range(C):
            if act[i]:
                cells.setdefault(5 * (y[i] >> 3) + (x[i] >> 3), []).append(i)
        pairs = sum(len(v) * (len(v) - 1) // 2 for v in cells.values())
        hits = sum(1 for v in cells.values() for a in range(len(v)) for b in range(a + 1, len(v))
                   if (x[v[a]], y[v[a]]) == (x[v[b]], y[v[b]]))
        live = [i for i in range(C) if act[i]]
        brute_hits = sum(1 for a in range(len(live)) for b in range(a + 1, len(live))
                         if (x[live[a]], y[live[a]]) == (x[live[b]], y[live[b]]))
        out.append({"active": act[:], "x": x[:], "y": y[:], "n": st["n"], "pairs": pairs, "hits": hits & 255,
                    "brute_pairs": len(live) * (len(live) - 1) // 2, "brute_hits": brute_hits,
                    "rejected": st["rej"], "dense": st["dense"]})
    return out


M = model(SCRIPT, len(frames))
mism = []
for i, (f, m) in enumerate(zip(frames, M)):
    for key in ("active", "n", "pairs", "hits", "rejected", "dense"):
        if f[key] != m[key]:
            mism.append((i, key, f[key], m[key]))
    if [f["x"][j] for j in range(C) if f["active"][j]] != [m["x"][j] for j in range(C) if m["active"][j]]:
        mism.append((i, "x"))
facts["mismatches"] = len(mism)
facts["mismatch_examples"] = mism[:5]
facts["grid_missed_hits"] = sum(1 for m in M if m["hits"] != m["brute_hits"])
facts["total_hits"] = sum(m["brute_hits"] for m in M)


# ---- the grid's own invariant: every active object is in exactly one list, the right one ----------
def check_lists(f):
    seen = []
    for c in range(25):
        i = f["head"][c]
        steps = 0
        while i != 0xFF and steps < 30:
            if not f["active"][i] or 5 * (f["y"][i] >> 3) + (f["x"][i] >> 3) != c:
                return False
            seen.append(i)
            i = f["next"][i]
            steps += 1
    return sorted(seen) == [i for i in range(C) if f["active"][i]]


facts["list_invariant_ok"] = sum(check_lists(f) for f in frames)
# ---- scenarios for the table -------------------------------------------------------------------
marks = {}
for i, (f, m) in enumerate(zip(frames, M)):
    key = (f["n"], f["dense"])
    marks.setdefault(key, []).append((f["pairs"], m["brute_pairs"], f["hits"], f["cycles"], i))
table = []
for (n, dense), rows in sorted(marks.items(), key=lambda kv: kv[1][0][4]):
    if len(rows) < 10:
        continue
    rows = rows[2:]
    table.append({"n": n, "dense": dense, "frames": len(rows), "pairs": [min(r[0] for r in rows), max(r[0] for r in rows)],
                  "brute": rows[0][1], "hits": max(r[2] for r in rows),
                  "cycles": [min(r[3] for r in rows), max(r[3] for r in rows)]})
facts["scenarios"] = table
facts["max_rejected"] = max(f["rejected"] for f in frames)
# ---- screenshots -------------------------------------------------------------------------------
cyc = [e["cycle"] for e in ev if e["name"] == "state"]
full = next(i for i, f in enumerate(frames) if f["n"] == 24) + 40
dense = max(range(len(frames)), key=lambda i: frames[i]["pairs"])
run_vice(BUILD / "full.png", cycles=cyc[full] + 2500, autostart=d / "build/test.prg")
run_vice(BUILD / "full_ed1.png", cycles=cyc[full] + 2500, autostart=d1 / "build/test.prg")
side_by_side([BUILD / "full_ed1.png", BUILD / "full.png"], BUILD / "fig_pool.png", scale=2)
facts["shots"] = {"full": [full, frames[full]["n"], frames[full]["pairs"], frames[full]["rejected"]],
                  "dense": [dense, frames[dense]["n"], frames[dense]["pairs"], frames[dense]["hits"]]}
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
