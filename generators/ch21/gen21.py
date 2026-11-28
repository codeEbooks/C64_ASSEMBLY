"""Chapter 21: Frame Meter. The first edition timed phases with the 8-bit raster register, so
every interval that crossed the end of a PAL frame (line 311 -> 0) or line 255 -> 256 was wrong.
This edition times them with CIA 2 timer A in cycles, subtracts a calibrated measuring overhead,
and is checked against VICE's own cycle counter, phase by phase, in seven load scenarios."""
import json
import re
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from testfeed import DOWN, FIRE, IDLE, UP, events, feed, monitor_file  # noqa: E402

REPO = ED2 / "repo" / "ch21"
BUILD = ED2 / "build" / "ch21"
BUILD.mkdir(parents=True, exist_ok=True)
ED1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch21_frame_meter/frame_meter.asm").read_text(encoding="utf-8")
facts = {}
SCRIPT = [(60, IDLE), (1, UP), (60, IDLE), (1, UP), (60, IDLE), (1, FIRE), (60, IDLE), (1, DOWN), (60, IDLE),
          (1, DOWN), (60, IDLE), (1, FIRE), (60, IDLE)]


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


def cut(s, start, end, new):
    i = s.index(start)
    j = s.index(end, i)
    return s[:i] + new + s[j:]


def add_test(s, name):
    s = rep(s, '!to "frame_meter.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    s = rep(s, "JOY2            = $dc00", "!ifdef TEST {\nJOY2            = test_joy\n} else {\nJOY2            = $dc00\n}")
    s = rep(s, "main_loop:\n    jsr wait_frame\n", "main_loop:\n    jsr wait_frame\n!ifdef TEST {\n    jsr test_feed\n}\n")
    # test-only labels around each phase body, for VICE's cycle counter
    n = [0]

    def body(m):
        n[0] += 1
        return m.group(0) + f"!ifdef TEST {{\nprobe_body_{n[0]}:\n}}\n"
    s = re.sub(r"    jsr begin_phase\n", body, s)
    k = [0]

    def end(m):
        k[0] += 1
        return f"!ifdef TEST {{\nprobe_end_{k[0]}:\n}}\n" + m.group(0)
    s = re.sub(r"    jsr end_phase\n", end, s)
    assert n[0] == k[0] == 4
    s = rep(s, "entity_count:      !byte 4", feed(SCRIPT) + "entity_count:      !byte 4")
    return s


# ---- first edition: label the raster reads and the stores ---------------------------------
e1 = ED1
e1 = rep(e1, "    lda RASTER\n    sta frame_start_line\n", "frame_read:\n    lda RASTER\n    sta frame_start_line\n")
e1 = rep(e1, "    sta VIC_BORDER\n    lda RASTER\n    sta phase_start_line\n",
         "    sta VIC_BORDER\nbegin_read:\n    lda RASTER\n    sta phase_start_line\n")
e1 = rep(e1, "    ldx phase_index\n    sta phase_last,x\n", "    ldx phase_index\nphase_measured:\n    sta phase_last,x\n")
e1 = rep(e1, "    sbc frame_start_line\n    sta frame_lines\n", "    sbc frame_start_line\nframe_measured:\n    sta frame_lines\n")
ed1_src = add_test(e1, "frame_meter_ed1")

# ---- second edition ------------------------------------------------------------------------
e2 = ED1
e2 = rep(e2, "FRAME_BUDGET    = 50", "FRAME_BUDGET    = 50*63          ; cycles: 50 PAL raster lines\n"
         "CIA2_TALO       = $dd04\nCIA2_TAHI       = $dd05\nCIA2_ICR        = $dd0d\nCIA2_CRA        = $dd0e")
e2 = rep(e2, "    lda RASTER\n    sta frame_start_line\n", "    jsr read_timer\n    sta frame_start_lo\n    stx frame_start_hi\n")
e2 = rep(e2, "release:\n", "release:\n    lda #0\n    sta CIA2_CRA            ; stop the timer\n")
e2 = rep(e2, "    sta stress_mode\n    sta max_frame_lines\n",
         "    sta stress_mode\n    sta max_frame_lo\n    sta max_frame_hi\n")
e2 = rep(e2, "    lda #MIN_ENTITIES\n    sta entity_count\n    rts\n", """    lda #MIN_ENTITIES
    sta entity_count
    lda #$7f
    sta CIA2_ICR            ; no NMI from CIA 2
    lda #$ff
    sta CIA2_TALO
    sta CIA2_TAHI
    lda #%00010001          ; load the latch, start, continuous: one count per cycle
    sta CIA2_CRA
; calibrate: an empty phase measures only the cost of measuring
    sei
    lda #0
    sta overhead
    ldx #PHASE_INPUT
    jsr begin_phase         ; nothing in between
    jsr end_phase           ; ... so this is pure overhead
    lda phase_lo+PHASE_INPUT
    sta overhead
    cli
    lda #0
    ldx #3
@clear:
    sta phase_lo,x
    sta phase_hi,x
    sta phase_max_lo,x
    sta phase_max_hi,x
    dex
    bpl @clear
    rts
""")
TIMING = """read_timer:                 ; A = low, X = high byte of CIA 2 timer A (counting down)
@again:
    ldx CIA2_TAHI
    lda CIA2_TALO
    cpx CIA2_TAHI           ; the high byte changed meanwhile: read again
    bne @again
    rts

begin_phase:
    stx phase_index
    sta VIC_BORDER
    jsr read_timer
    sta phase_start_lo
    stx phase_start_hi
    rts

end_phase:
    jsr read_timer
    sta now_lo
    stx now_hi
    lda phase_start_lo      ; elapsed = start - now (the timer counts down) - overhead
    sec
    sbc now_lo
    sta elapsed_lo
    lda phase_start_hi
    sbc now_hi
    sta elapsed_hi
    lda elapsed_lo
    sec
    sbc overhead
    sta elapsed_lo
    lda elapsed_hi
    sbc #0
    sta elapsed_hi
    tay
    ldx phase_index
    lda elapsed_lo
phase_measured:             ; A = low, Y = high, X = phase
    sta phase_lo,x
    tya
    sta phase_hi,x
    cmp phase_max_hi,x      ; keep the largest value, high byte first
    bcc @done
    bne @new
    lda elapsed_lo
    cmp phase_max_lo,x
    bcc @done
@new:
    lda elapsed_lo
    sta phase_max_lo,x
    lda elapsed_hi
    sta phase_max_hi,x
@done:
    lda #0
    sta VIC_BORDER
    rts

finish_frame:
    jsr read_timer
    sta now_lo
    stx now_hi
    lda frame_start_lo
    sec
    sbc now_lo
    sta frame_lo
    lda frame_start_hi
    sbc now_hi
    sta frame_hi
    tay
    lda frame_lo
frame_measured:             ; A = low, Y = high
    cpy max_frame_hi
    bcc @budget
    bne @new
    cmp max_frame_lo
    bcc @budget
@new:
    sta max_frame_lo
    sty max_frame_hi
@budget:
    lda #0
    sta budget_over
    lda frame_lo
    cmp #<FRAME_BUDGET
    lda frame_hi
    sbc #>FRAME_BUDGET
    bcc @done
    lda #1
    sta budget_over
@done:
    rts

"""
e2 = cut(e2, "begin_phase:", "snapshot_input:", TIMING)


def w(val, col):
    return f"    lda {val}\n    ldx #{col}\n    jsr write_hex\n"


PUB = ("publish_hud:\n" + w("entity_count", 2) + w("frame_hi", 8) + w("frame_lo", 10) + w("max_frame_hi", 16)
       + w("max_frame_lo", 18)
       + "".join(w(f"phase_hi+{p}", 40 + c) + w(f"phase_lo+{p}", 42 + c)
                 for p, c in (("PHASE_INPUT", 2), ("PHASE_LOGIC", 9), ("PHASE_COLLISION", 16), ("PHASE_RENDER", 23)))
       + w("overhead", 72)
       + """    ldx #0
    lda budget_over
    beq @status
    ldx #2
@status:
    lda status_text,x
    sta SCREEN+22
    lda status_text+1,x
    sta SCREEN+23
    lda stress_mode
    ora #$30
    sta SCREEN+106
    rts

""")
e2 = cut(e2, "publish_hud:", "write_hex:", PUB)
ROW0 = "n:04  f:0000  m:0000  ok  budget:0c4e   "
ROW1 = "i:0000 l:0000 c:0000 r:0000 ovh:00      "
assert len(ROW0) == len(ROW1) == 40 and 50 * 63 == 0x0C4E
e2 = rep(e2, 'hud_template:\n    !scr "n:04 i:00 l:00 c:00 r:00 f:00 m:00 ok   "',
         f'hud_template:\n    !scr "{ROW0}"\nhud_row1:\n    !scr "{ROW1}"')
e2 = rep(e2, "    lda control_text,x\n    sta SCREEN+80,x\n    lda #1\n    sta COLOR_RAM,x\n",
         "    lda control_text,x\n    sta SCREEN+80,x\n    lda hud_row1,x\n    sta SCREEN+40,x\n    lda #1\n"
         "    sta COLOR_RAM,x\n    sta COLOR_RAM+40,x\n")
e2 = rep(e2, """phase_index:       !byte 0
phase_start_line:  !byte 0
frame_start_line:  !byte 0
phase_last:        !fill 4,0
phase_max:         !fill 4,0
frame_lines:       !byte 0
max_frame_lines:   !byte 0
""", """phase_index:       !byte 0
phase_start_lo:    !byte 0
phase_start_hi:    !byte 0
frame_start_lo:    !byte 0
frame_start_hi:    !byte 0
now_lo:            !byte 0
now_hi:            !byte 0
elapsed_lo:        !byte 0
elapsed_hi:        !byte 0
overhead:          !byte 0
phase_lo:          !fill 4,0
phase_hi:          !fill 4,0
phase_max_lo:      !fill 4,0
phase_max_hi:      !fill 4,0
frame_lo:          !byte 0
frame_hi:          !byte 0
max_frame_lo:      !byte 0
max_frame_hi:      !byte 0
""")
assert "RASTER\n    sec" not in e2
ed2_src = add_test(e2, "frame_meter")

# ---- build ---------------------------------------------------------------------------------
NAMES = {"ed1": "frame_meter_ed1", "ed2": "frame_meter"}
for ed, src in (("ed1", ed1_src), ("ed2", ed2_src)):
    d = REPO / NAMES[ed]
    write_project(d, {"src/main.asm": src})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    facts[f"{ed}_size"] = prg.stat().st_size
    rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
    assert "Error" not in msg, msg


def trace(ed):
    lab = labels(REPO / NAMES[ed] / "build/test.vs")
    probes, names = [], {}

    def add(label, cmd, name):
        probes.append((lab[label], cmd))
        names[len(probes)] = name
    for k in range(1, 5):
        add(f"probe_body_{k}", None, f"body{k}")
        add(f"probe_end_{k}", None, f"end{k}")
    add("phase_measured", None, "measured")
    add("frame_measured", None, "frame")
    add("publish_hud", f"m {lab['entity_count']:04x} {lab['stress_mode']:04x}", "load")
    if ed == "ed1":
        add("frame_read", "r", "frame_read")
        add("begin_read", "r", "begin_read")
        add("end_phase", "r", "end_read")
        add("finish_frame", "r", "finish_read")
    mon = BUILD / f"mon_{ed}.txt"
    monitor_file(mon, probes)
    run_vice(None, cycles=12_000_000, autostart=REPO / NAMES[ed] / "build/test.prg", moncommands=mon,
             monlog=BUILD / f"mon_{ed}.log", timeout=400)
    return events((BUILD / f"mon_{ed}.log").read_text(encoding="latin-1"), names), lab


def frames_of(ev):
    """Split the event stream into frames, each ending with the HUD update ("load")."""
    out, cur = [], []
    for e in ev:
        cur.append(e)
        if e["name"] == "load":
            out.append(cur)
            cur = []
    return out[1:]


PH = ["input", "logic", "collision", "render"]
results = {}
for ed in ("ed1", "ed2"):
    ev, lab = trace(ed)
    rows = []
    for fr in frames_of(ev):
        names = [e["name"] for e in fr]
        if "load" not in names or names.count("measured") != 4:
            continue
        load = next(e for e in fr if e["name"] == "load")["mem"]
        r = {"n": load[0], "stress": load[1]}
        meas = [e for e in fr if e["name"] == "measured"]
        for k in range(4):
            b = next(e for e in fr if e["name"] == f"body{k + 1}")
            en = next(e for e in fr if e["name"] == f"end{k + 1}")
            r[f"true_{PH[k]}"] = en["cycle"] - b["cycle"]
            r[f"meas_{PH[k]}"] = meas[k]["a"] + (256 * meas[k]["y"] if ed == "ed2" else 0)
        if ed == "ed1":
            br = [e for e in fr if e["name"] == "begin_read"]
            er = [e for e in fr if e["name"] == "end_read"]
            for k in range(4):
                r[f"line_true_{PH[k]}"] = (er[k]["line"] - br[k]["line"]) % 312
                r[f"lines_{PH[k]}"] = (br[k]["line"], er[k]["line"])
            fr0 = next(e for e in fr if e["name"] == "frame_read")
            fi = next(e for e in fr if e["name"] == "finish_read")
            r["frame_true_lines"] = (fi["line"] - fr0["line"]) % 312
            r["frame_lines_span"] = (fr0["line"], fi["line"])
        r["meas_frame"] = next(e for e in fr if e["name"] == "frame")["a"] + (
            256 * next(e for e in fr if e["name"] == "frame")["y"] if ed == "ed2" else 0)
        rows.append(r)
    results[ed] = rows
    facts[f"{ed}_frames"] = len(rows)

# ---- the second edition against VICE's cycle counter -----------------------------------------
diffs = [r[f"meas_{p}"] - r[f"true_{p}"] for r in results["ed2"] for p in PH]
facts["ed2_diff_counts"] = {str(k): diffs.count(k) for k in sorted(set(diffs))}
lab2 = labels(REPO / "frame_meter/build/test.vs")
# ---- scenario table: worst case per scenario -----------------------------------------------------
scen = defaultdict(list)
for r in results["ed2"]:
    scen[(r["n"], r["stress"])].append(r)
table = []
for key in [(4, 0), (8, 0), (12, 0), (12, 1), (8, 1), (4, 1)]:
    rs = scen[key][2:]                     # skip the frames of the change itself
    table.append({"n": key[0], "stress": key[1], "frames": len(rs),
                  **{p: [min(r[f"meas_{p}"] for r in rs), max(r[f"meas_{p}"] for r in rs)] for p in PH},
                  "frame": [min(r["meas_frame"] for r in rs), max(r["meas_frame"] for r in rs)]})
facts["scenarios"] = table
# ---- the first edition: raster arithmetic against the true line count ----------------------------
bad = []
for r in results["ed1"]:
    for p in PH:
        if r[f"meas_{p}"] != r[f"line_true_{p}"]:
            bad.append((p, r[f"lines_{p}"], r[f"meas_{p}"], r[f"line_true_{p}"]))
facts["ed1_phase_errors"] = len(bad)
facts["ed1_phase_total"] = 4 * len(results["ed1"])
facts["ed1_error_examples"] = sorted({(p, s[0], s[1], m, t) for p, s, m, t in bad}, key=lambda x: -abs(x[3] - x[4]))[:6]
ferr = [(r["frame_lines_span"], r["meas_frame"], r["frame_true_lines"]) for r in results["ed1"]
        if r["meas_frame"] != r["frame_true_lines"]]
facts["ed1_frame_errors"] = len(ferr)
facts["ed1_frame_examples"] = ferr[:3]
facts["ed1_frame_span_example"] = results["ed1"][5]["frame_lines_span"]
facts["ed1_render_example"] = {k: results["ed1"][5][k] for k in ("lines_render", "meas_render", "line_true_render",
                                                                      "true_render")}
facts["overhead_label"] = f"${lab2['overhead']:04X}"

# ---- screenshots: twelve entities, stress on -------------------------------------------------
cyc = {}
for ed in ("ed1", "ed2"):
    lg = (BUILD / f"mon_{ed}.log").read_text(encoding="latin-1")
    ev = events(lg, {1: "body1"})
    k = next(i for i, r in enumerate(results[ed]) if (r["n"], r["stress"]) == (12, 1)) + 20
    cyc[ed] = ev[k]["cycle"] + 19656 - 2000
    run_vice(BUILD / f"meter_{ed}.png", cycles=cyc[ed], autostart=REPO / NAMES[ed] / "build/test.prg")
side_by_side([BUILD / "meter_ed1.png", BUILD / "meter_ed2.png"], BUILD / "fig_meter.png", scale=2, crop=None)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
(BUILD / "results.json").write_text(json.dumps(results), encoding="utf-8")
print(json.dumps(facts, indent=1))
