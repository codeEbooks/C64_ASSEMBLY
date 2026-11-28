"""Shared machinery for chapter labs.

A lab is an ACME project whose main.asm contains `lab:` ... `lab_end:` and
section labels `ex_*`.  run_lab() assembles it, runs it in VICE with the
screen blanked and interrupts off (the source must do that, see LAB_PRELUDE),
traces every instruction in [lab, lab_end], replays the same bytes on the
independent model (m6502.CPU) and asserts that registers, flags and cycles
agree.  It returns {section: [records]}.
"""
import json
import re
import shutil
from pathlib import Path

from c64env import acme, run_vice
from m6502 import CPU

STUB = """\
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0
"""

# measured code runs with SEI and DEN=0, so no IRQ and no badlines steal cycles
LAB_PRELUDE = STUB + """
start:
    sei
    lda $d011
    sta saved_d011
    and #%11101111          ; DEN=0: screen blanked, no badlines
    sta $d011
    ldx #2                  ; two complete frames with DEN=0
frame:
-   bit $d011
    bpl -
-   bit $d011
    bmi -
    dex
    bne frame
    jsr lab
    lda saved_d011
    sta $d011
    cli
    rts
saved_d011: !byte 0
"""

TR = re.compile(r"^\.C:([0-9a-f]{4})  ((?:[0-9A-F]{2} ?){1,3}) +(\S.*?) +- A:([0-9a-fA-F]{2}) "
                r"X:([0-9a-fA-F]{2}) Y:([0-9a-fA-F]{2}) SP:([0-9a-fA-F]{2}) ([.A-Z-]{8}) +(\d+)$", re.M)


def labels(vs):
    out = {}
    for l in Path(vs).read_text().splitlines():
        m = re.match(r"al C:([0-9a-f]{4}) \.(\S+)", l)
        if m:
            out[m.group(2)] = int(m.group(1), 16)
    return out


def build(projdir, extra=()):
    d = Path(projdir)
    (d / "build").mkdir(exist_ok=True)
    name = re.search(r'!to "build/(\w+)\.prg"', (d / "src/main.asm").read_text()).group(1)
    rc, msg = acme("src/main.asm", None, d, ("--strict-segments", "--report", f"build/{name}.report",
                                            "--vicelabels", f"build/{name}.vs", *extra))
    return rc, msg, d / "build" / f"{name}.prg", d / "build" / f"{name}.vs"


def write_project(root, files):
    root = Path(root)
    shutil.rmtree(root, ignore_errors=True)
    for rel, text in files.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")
    return root


def run_lab(projdir, workdir, cycles=12_000_000):
    rc, msg, prg, vs = build(projdir)
    assert rc == 0, msg
    L = labels(vs)
    workdir = Path(workdir)
    mon = workdir / "mon_lab.txt"
    hi = L.get("lab_code_end", L["lab_end"])     # subroutines may live after lab_end
    mon.write_text(f'trace exec {L["lab"]:04x} {hi:04x}\n', encoding="ascii")
    run_vice(None, cycles=cycles, autostart=prg, moncommands=mon, monlog=workdir / "mon_lab.log")
    log = (workdir / "mon_lab.log").read_text(encoding="latin-1").replace("\r", "")
    trace = [dict(pc=int(m[1], 16), bytes=m[2].strip(), text=m[3].strip(), a=int(m[4], 16), x=int(m[5], 16),
                  y=int(m[6], 16), sp=int(m[7], 16), p=m[8], cyc=int(m[9])) for m in TR.finditer(log)]
    trace = [t for t in trace if L["lab"] <= t["pc"] <= hi]
    end = next(i for i, t in enumerate(trace) if t["pc"] == L["lab_end"])
    trace = trace[:end + 1]
    assert trace and trace[0]["pc"] == L["lab"], len(trace)
    measured = []
    for i in range(len(trace) - 1):
        t, n = trace[i], trace[i + 1]
        measured.append({"pc": t["pc"], "bytes": t["bytes"], "text": t["text"], "a": n["a"], "x": n["x"],
                         "y": n["y"], "sp": n["sp"], "p": n["p"], "cycles": n["cyc"] - t["cyc"]})
    mem = bytearray(65536)
    raw = prg.read_bytes()
    load = raw[0] | raw[1] << 8
    mem[load:load + len(raw) - 2] = raw[2:]
    t0 = trace[0]
    p0 = sum(v for c, v in zip("NV-BDIZC", (128, 64, 32, 16, 8, 4, 2, 1)) if t0["p"]["NV-BDIZC".index(c)] == c)
    cpu = CPU(mem, t0["pc"], t0["a"], t0["x"], t0["y"], t0["sp"], p0)
    bad = []
    for i, m in enumerate(measured):
        c0 = cpu.cycles
        info = cpu.step()
        got = {"a": cpu.a, "x": cpu.x, "y": cpu.y, "cycles": cpu.cycles - c0,
               "p": cpu.flags_str().replace("B", ".")}
        m.update(ea=info["ea"], crossed=info["crossed"], taken=info.get("taken"))
        for k in ("a", "x", "y", "cycles"):
            if got[k] != m[k]:
                bad.append((i, m["text"], k, got[k], m[k]))
        if got["p"] != m["p"].replace("B", "."):
            bad.append((i, m["text"], "p", got["p"], m["p"]))
        if cpu.pc != (measured[i + 1]["pc"] if i + 1 < len(measured) else L["lab_end"]):
            bad.append((i, m["text"], "pc", cpu.pc, None))
    assert not bad, bad[:8]
    starts = {v: k for k, v in L.items() if k.startswith("ex_")}
    out, cur = {}, None
    for m in measured:                       # sections follow execution order
        cur = starts.get(m["pc"], cur)
        if cur:
            out.setdefault(cur, []).append(m)
    (workdir / "lab.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    return out, len(measured), L, cpu


def lab_block(src_lines, label):
    """Source lines from `label:` to the next '; ----' separator, and the 1-based first line."""
    i = src_lines.index(label + ":")
    j = i + 1
    while j < len(src_lines) and not src_lines[j].startswith("; ----") and src_lines[j] != "lab_end:":
        j += 1
    return src_lines[i:j], i + 1


def flags4(p):
    """NV-BDIZC -> 'NVZC' with dots."""
    return p[0] + p[1] + p[6] + p[7]
