"""Shared paths and helpers for the generators.

Every other tool imports this module, so the location of ACME and VICE
is written down exactly once. Set the environment variables ACME (the
ACME 0.97 executable) and VICE_BIN (the folder with x64sc, c1541, petcat).
The generators were written for the authors' workspace: ED2 is the folder
that contains repo/ and build/; the first-edition sources they compare
against are the *_ed1 projects in this repository.
"""
from pathlib import Path
import hashlib
import os
import subprocess

ED2 = Path(os.environ.get("C64BOOK_ROOT", Path(__file__).resolve().parents[3]))
ROOT = ED2.parent
ACME = Path(os.environ.get("ACME", "acme"))
VICE_BIN = Path(os.environ.get("VICE_BIN", "vice/bin"))
X64SC = VICE_BIN / "x64sc.exe"


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def acme(src, out, cwd, extra=()):
    """Assemble src -> out (cbm format: two-byte load address first)."""
    cmd = [str(ACME), *extra, str(src)] if out is None else           [str(ACME), "-f", "cbm", "-o", str(out), *extra, str(src)]
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    msg = (r.stdout + r.stderr).strip()
    return r.returncode, msg


PETCAT = VICE_BIN / "petcat.exe"


def petcat(bas, prg):
    """Tokenise a BASIC V2 text file (lower case = unshifted) into a PRG at $0801."""
    r = subprocess.run([str(PETCAT), "-w2", "-o", str(prg), "--", str(bas)], capture_output=True, text=True)
    return r.returncode, (r.stdout + r.stderr).strip()


def run_vice(png=None, cycles=30_000_000, autostart=None, keybuf=None, moncommands=None,
             monlog=None, timeout=180, cwd=None, drive8=None, extra=()):
    """General VICE run: optional autostart PRG, typed keyboard input, monitor
    command file (use 'trace exec ADDR' + 'command N "..."' so nothing stops),
    monitor log and exit screenshot.  All paths are made absolute."""
    cmd = [str(X64SC), "-default", "-silent", "-warp", "-sounddev", "dummy", "+autostart-delay-random"]
    if autostart:
        cmd += ["-autostartprgmode", "1", "-autostart", str(Path(autostart).resolve())]
    if drive8:      # a host folder as disk drive 8 (LOAD"NAME",8,1 works)
        cmd += ["+drive8truedrive", "-trapdevice8", "-fs8", str(Path(drive8).resolve())]
    if keybuf:
        cmd += ["-keybuf", keybuf]
    cmd += list(extra)
    if moncommands:
        cmd += ["-moncommands", str(Path(moncommands).resolve())]
    if monlog:
        Path(monlog).unlink(missing_ok=True)
        cmd += ["-monlog", "-monlogname", str(Path(monlog).resolve())]
    cmd += ["-limitcycles", str(cycles)]
    if png:
        Path(png).unlink(missing_ok=True)
        cmd += ["-exitscreenshot", str(Path(png).resolve())]
    try:
        subprocess.run(cmd, cwd=cwd, capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return False
    return png is None or Path(png).exists()


def capture(prg, png, cycles=60_000_000, cwd=None, timeout=120, extra=()):
    """Autostart a PRG in x64sc (PAL, default settings, warp, no sound) and
    save a screenshot after `cycles` CPU cycles.  Deterministic: two runs
    of the same PRG give byte-identical PNGs (checked 2026-11-27)."""
    # +autostart-delay-random is essential: VICE randomises the autostart
    # delay by default, which shifts every later frame and breaks
    # reproducibility (seen on 6 of 26 programs, 2026-11-27).
    cmd = [str(X64SC), "-default", "-silent", "-warp", "-sounddev", "dummy",
           "+autostart-delay-random",
           "-autostartprgmode", "1", "-autostart", str(prg),
           "-limitcycles", str(cycles), "-exitscreenshot", str(png), *extra]
    try:
        subprocess.run(cmd, cwd=cwd, capture_output=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return False
    return Path(png).exists()


def record_audio(prg, wav, cycles, png=None, timeout=300):
    """Run a PRG at real speed with VICE's WAV sound device (warp mode records no sound).
    The WAV is 48 kHz, 16-bit mono.  Returns True if samples were written."""
    cmd = [str(X64SC), "-default", "-silent", "-sound", "+autostart-delay-random",
           "-sounddev", "wav", "-soundarg", str(Path(wav).resolve()),
           "-autostartprgmode", "1", "-autostart", str(Path(prg).resolve()),
           "-limitcycles", str(cycles)]
    if png:
        cmd += ["-exitscreenshot", str(Path(png).resolve())]
    Path(wav).unlink(missing_ok=True)
    subprocess.run(cmd, capture_output=True, timeout=timeout)
    return Path(wav).exists() and Path(wav).stat().st_size > 1000
