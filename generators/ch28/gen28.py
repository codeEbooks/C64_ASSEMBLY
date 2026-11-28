"""Chapter 28: Release Sentinel. A boot-qualification program and an 8 KB reset-probe cartridge,
run through a release matrix: PAL and NTSC, with and without the cartridge, cold boot and a reset.
First-edition faults found:
  * the cartridge wrote the 6510 port's direction register ($00) before its data register ($01);
    the port then drove 0 onto LORAM/HIRAM, the cartridge mapped itself out, and the CPU ran into
    RAM ($00 = BRK): with the cartridge plugged in the machine never booted;
  * the report used PLOT with the carry set, which *reads* the cursor; every result was printed
    after the last line of text instead of in its field."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from testfeed import events, monitor_file  # noqa: E402

REPO = ED2 / "repo" / "ch28"
BUILD = ED2 / "build" / "ch28"
BUILD.mkdir(parents=True, exist_ok=True)
SD = ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch28_release_sentinel"
SENT = (SD / "release_sentinel.asm").read_text(encoding="utf-8")
PROBE = (SD / "reset_probe.asm").read_text(encoding="utf-8")
MANI = (SD / "release_manifest.txt").read_text(encoding="utf-8")
facts = {}


def rep(s, a, b, n=1):
    assert s.count(a) >= n, a[:70]
    return s.replace(a, b) if n > 1 else s.replace(a, b, 1)


def sentinel(src, name):
    s = rep(src, '!to "release_sentinel.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    s = rep(s, "    jsr render_report\n@wait:", "    jsr render_report\n!ifdef TEST {\nreport_done:\n    nop                     ; test only: a probe address that runs once\n}\n@wait:")
    return s


def probe(src, name):
    return rep(src, '!to "reset_probe.bin", plain', f'!cpu 6510\n!to "build/{name}.bin", plain')


s2 = rep(SENT, "    sec\n    jsr PLOT\n", "    clc                     ; carry clear: PLOT moves the cursor (set: it reads it)\n"
         "    jsr PLOT\n", n=4)
assert s2.count("clc                     ; carry clear: PLOT") == 4
p2 = rep(PROBE, "    lda #$2f\n    sta $00\n    lda #$37\n    sta $01\n",
         "    lda #$37                ; data register first: LORAM/HIRAM/CHAREN = 1 ...\n    sta $01\n"
         "    lda #$2f                ; ... then the directions, so the pins never drive 0\n    sta $00\n")
NAMES = {"ed1": ("release_sentinel_ed1", "reset_probe_ed1"), "ed2": ("release_sentinel", "reset_probe")}
files = {}
for ed, (ss, ps) in (("ed1", (SENT, PROBE)), ("ed2", (s2, p2))):
    sn, pn = NAMES[ed]
    d = REPO / sn
    write_project(d, {"src/main.asm": sentinel(ss, sn), "src/reset_probe.asm": probe(ps, pn),
                      "release_manifest.txt": MANI.replace("release_sentinel.prg", f"{sn}.prg")
                      .replace("reset_probe.bin", f"{pn}.bin")})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    rc, msg = acme("src/reset_probe.asm", None, d)
    assert rc == 0, msg
    rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
    assert "Error" not in msg, msg
    files[ed] = {"prg": prg, "bin": d / f"build/{pn}.bin", "test": d / "build/test.prg", "vs": d / "build/test.vs"}
    facts[f"{ed}_sizes"] = [prg.stat().st_size, (d / f"build/{pn}.bin").stat().st_size]
facts["manifest_sizes"] = [int(re.search(r"EXPECTED_MAIN_SIZE=(\d+)", MANI).group(1)),
                           int(re.search(r"EXPECTED_CART_SIZE=(\d+)", MANI).group(1))]


def screen_text(mem):
    out = []
    for r in range(13):
        row = mem[r * 40:(r + 1) * 40]
        t = ""
        for v in row:
            v &= 0x7F
            t += chr(v + 64) if 1 <= v <= 26 else chr(v) if 32 <= v < 64 else "@" if v == 0 else "?"
        out.append(t.rstrip())
    return out


# ---- the release matrix ---------------------------------------------------------------------------------------
matrix = []
for ed in ("ed1", "ed2"):
    lb = labels(files[ed]["vs"])
    for video in ("PAL", "NTSC"):
        for cart in (False, True):
            extra = (["-ntsc"] if video == "NTSC" else []) + (["-cart8", str(files[ed]["bin"])] if cart else [])
            monitor_file(BUILD / "mon.txt", [(lb["report_done"], "m 0400 0607"),
                                             (lb["report_done"], f"m {lb['failure_bits']:04x} {lb['raster_wraps']:04x}")])
            png = BUILD / f"m_{ed}_{video}_{'cart' if cart else 'nocart'}.png"
            run_vice(png, cycles=8_000_000, autostart=files[ed]["test"], moncommands=BUILD / "mon.txt",
                     monlog=BUILD / "mon.log", extra=tuple(extra))
            ev = events((BUILD / "mon.log").read_text(encoding="latin-1"), {1: "screen", 2: "vars"})
            row = {"edition": ed, "video": video, "cart": cart, "reported": bool(ev)}
            if ev:
                txt = screen_text(next(e for e in ev if e["name"] == "screen")["mem"])
                v = next(e for e in ev if e["name"] == "vars")["mem"]
                row.update(failure_bits=v[0], passes=v[1], video_standard=v[2], cartridge_seen=v[3], raster_wraps=v[5],
                           lines=[txt[3], txt[4], txt[5], txt[6], txt[11]])
            matrix.append(row)
            print(row)
facts["matrix"] = matrix

# ---- boot with the cartridge, and a reset with it plugged in ------------------------------------------------------
for ed in ("ed1", "ed2"):
    run_vice(BUILD / f"boot_{ed}.png", cycles=4_000_000, extra=("-cart8", str(files[ed]["bin"])))
    monitor_file(BUILD / "mon.txt", [(0x8009, None), (0xE394, None)])
    run_vice(None, cycles=4_000_000, extra=("-cart8", str(files[ed]["bin"])), moncommands=BUILD / "mon.txt",
             monlog=BUILD / "mon_boot.log")
    ev = events((BUILD / "mon_boot.log").read_text(encoding="latin-1"), {1: "cart", 2: "basic"})
    facts[f"{ed}_boot"] = [e["name"] for e in ev]
    # where did the first edition's cartridge stop? trace its first instructions
    monitor_file(BUILD / "mon.txt", [])
    (BUILD / "mon.txt").write_text("trace exec 8009 8030\n", encoding="ascii")
    run_vice(None, cycles=3_000_000, extra=("-cart8", str(files[ed]["bin"])), moncommands=BUILD / "mon.txt",
             monlog=BUILD / "mon_cart.log")
    tr = [l for l in (BUILD / "mon_cart.log").read_text(encoding="latin-1").replace(chr(13), "").splitlines()
          if l.startswith(".C:80")]
    facts[f"{ed}_cart_trace"] = [re.sub(r"\s+", " ", l[:40]).strip() for l in tr[:6]]
# reset with the cartridge after the report: the reset path must boot again
lb = labels(files["ed2"]["vs"])
(BUILD / "mon.txt").write_text(f"trace exec {lb['report_done']:04x}\ncommand 1 \"reset 0\"\ntrace exec 8009\ntrace exec e394\n",
                               encoding="ascii")
run_vice(BUILD / "reset_ed2.png", cycles=12_000_000, autostart=files["ed2"]["test"], moncommands=BUILD / "mon.txt",
         monlog=BUILD / "mon_reset.log", extra=("-cart8", str(files["ed2"]["bin"])))
ev = events((BUILD / "mon_reset.log").read_text(encoding="latin-1"), {1: "report", 2: "cart", 3: "basic"})
facts["ed2_reset_sequence"] = [e["name"] for e in ev]
side_by_side([BUILD / "m_ed1_PAL_nocart.png", BUILD / "m_ed2_PAL_nocart.png"], BUILD / "fig_report.png", scale=2, crop=None)
side_by_side([BUILD / "boot_ed1.png", BUILD / "boot_ed2.png"], BUILD / "fig_boot.png", scale=2, crop=None)
side_by_side([BUILD / "m_ed2_NTSC_cart.png", BUILD / "reset_ed2.png"], BUILD / "fig_matrix.png", scale=2, crop=None)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k != "matrix"}, indent=1))
