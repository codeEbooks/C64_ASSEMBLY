"""Chapter 14: Pattern Pilot. Checks the PAL and NTSC note tables against equal temperament,
records the music on a PAL and on an NTSC machine and measures row time and pitch, and shows
what happens to the tempo on NTSC without the phase accumulator."""
import json
import math
import re
import subprocess
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from audio import load, pitch, spectrogram  # noqa: E402
from c64env import ED2, ROOT, X64SC, acme  # noqa: E402
from figures import to_print  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch14"
BUILD = ED2 / "build" / "ch14"
BUILD.mkdir(parents=True, exist_ok=True)
CLOCK = {"PAL": 985248, "NTSC": 1022727}
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch14_pattern_pilot/pattern_pilot.asm").read_text(encoding="utf-8")
src = ed1.replace('!to "pattern_pilot.prg", cbm', '!cpu 6510\n!to "build/pattern_pilot.prg", cbm', 1)
write_project(REPO / "pattern_pilot", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "pattern_pilot")
assert rc == 0, msg
facts["size"] = prg.stat().st_size


# ---- the note tables, checked against equal temperament (C2 = 65.406 Hz) -----------
def table(name):
    m = re.search(name + r":\n((?:!byte .*\n)+)", src)
    return [int(v.strip().lstrip("$"), 16) for line in m.group(1).splitlines() for v in line[6:].split(",")]


for std in ("PAL", "NTSC"):
    lo, hi = table(f"{std.lower()}_note_lo"), table(f"{std.lower()}_note_hi")
    worst = 0.0
    for n, (l, h) in enumerate(zip(lo, hi)):
        f = (h * 256 + l) * CLOCK[std] / 2 ** 24
        target = 65.406 * 2 ** (n / 12)
        worst = max(worst, abs(1200 * math.log2(f / target)))
    facts[f"{std}_table_worst_cents"] = round(worst, 2)
    facts[f"{std}_table_notes"] = len(lo)


def record(prg, wav, ntsc=False, cycles=14_000_000):
    cmd = [str(X64SC), "-default", "-silent", "-sound", "+autostart-delay-random", "-sounddev", "wav",
           "-soundarg", str(Path(wav).resolve()), "-autostartprgmode", "1", "-autostart", str(Path(prg).resolve()),
           "-limitcycles", str(cycles)]
    if ntsc:
        cmd.insert(3, "-ntsc")
    Path(wav).unlink(missing_ok=True)
    subprocess.run(cmd, capture_output=True, timeout=400)


def onsets(x, sr, thr):
    """Times where the high-passed signal (the noise drum) jumps above thr."""
    hp = np.diff(x)
    h = int(0.004 * sr)
    env = np.array([np.abs(hp[i:i + h]).max() for i in range(0, len(hp) - h, h)])
    out, last = [], -1
    for i, v in enumerate(env):
        t = i * 0.004
        if v > thr and (not out or t - out[-1] > 0.08):
            out.append(t)
    return out


def row_time(on):
    """Smallest spacing between drum hits, refined by a least-squares fit over all hits."""
    gaps = np.diff(on)
    base = np.median(gaps[gaps < np.median(gaps) * 1.5]) / 2      # drums fall every 2 or 4 rows
    k = np.round((np.array(on) - on[0]) / base)
    slope = np.polyfit(k, on, 1)[0]
    return float(slope)


def row_period(prg, vs, ntsc):
    """Trace fetch_rows (one call per row) and return the median cycles between rows."""
    L = labels(vs)
    mon = BUILD / "mon_rows.txt"
    mon.write_text(f'trace exec {L["fetch_rows"]:04x}\n', encoding="ascii")
    cmd = [str(X64SC), "-default", "-silent", "-warp", "-sounddev", "dummy", "+autostart-delay-random",
           "-autostartprgmode", "1", "-autostart", str(Path(prg).resolve()), "-moncommands", str(mon.resolve()),
           "-monlog", "-monlogname", str((BUILD / "mon_rows.log").resolve()), "-limitcycles", "8000000"]
    if ntsc:
        cmd.insert(3, "-ntsc")
    (BUILD / "mon_rows.log").unlink(missing_ok=True)
    subprocess.run(cmd, capture_output=True, timeout=300)
    lg = (BUILD / "mon_rows.log").read_text(encoding="latin-1").replace(chr(13), "")
    st = [int(v) for v in re.findall(rf"^\.C:{L['fetch_rows']:04x} .* (\d+)$", lg, re.M)]
    d = np.diff(st)
    return int(round(d.mean())), int(d.min()), int(d.max()), len(st)


for std, ntsc in (("PAL", False), ("NTSC", True)):
    med, lo, hi, n = row_period(prg, vs, ntsc)
    facts[f"{std}_row_cycles"] = [med, lo, hi, n]
    facts[f"{std}_row_s"] = round(med / CLOCK[std], 4)
    wav = BUILD / f"music_{std}.wav"
    record(prg, wav, ntsc)
    x, sr = load(wav)
    env = np.array([np.abs(x[i:i + 240]).max() for i in range(0, len(x) - 240, 240)])
    start = next(i for i, v in enumerate(env) if v > 1000 and i > 50) * 240 / sr
    facts[f"{std}_bass_hz"] = round(pitch(x, sr, start + 0.15, start + 0.45, fmin=50, fmax=90), 2)
    if std == "PAL":
        spectrogram(x, sr, BUILD / "fig_music.png", fmax=1400, t_from=start, t_to=start + 3.84, dyn=36)
        facts["spectrum_from"] = round(start, 2)

# ---- without the phase accumulator, on NTSC ------------------------------------------
bad = src.replace("build/pattern_pilot.prg", "build/no_phase.prg").replace(
    """    lda phase
    clc
    adc #LOGICAL_HZ
    sta phase
    cmp frame_hz
    bcc @exit
    sbc frame_hz
    sta phase
    jsr music_tick""", """    jsr music_tick          ; BUG: one tick per frame, 60 per second on NTSC""")
assert bad != src
write_project(REPO / "no_phase", {"src/main.asm": bad})
rc, msg, bprg, _ = build(REPO / "no_phase")
assert rc == 0, msg
bl = BUILD / "no_phase.vs"
med, lo, hi, n = row_period(bprg, REPO / "no_phase/build/no_phase.vs", True)
facts["NTSC_nophase_row_cycles"] = [med, lo, hi, n]
facts["NTSC_nophase_row_s"] = round(med / CLOCK["NTSC"], 4)
facts["model_row_s"] = 6 / 50
facts["model_bpm"] = 60 / (6 / 50 * 4)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
