"""A run-length joystick script for test builds (chapters 21-29).

TEST_FEED is ACME source: `jsr test_feed` once per frame writes the next joystick byte to
`test_joy`. The script is a list of (frames, value) pairs, so long scenarios fit in a few bytes.
Use `script_asm([(60, 0xff), (1, UP), ...])` to produce the `script:` table."""
import re
from pathlib import Path

UP, DOWN, LEFT, RIGHT, FIRE, IDLE = 0xFE, 0xFD, 0xFB, 0xF7, 0xEF, 0xFF

TEST_FEED = """!ifdef TEST {
; ---- test only: a run-length script of joystick bytes, one byte per frame ----
test_feed:
    lda run_left
    bne @same
    ldx script_pos
    cpx #script_end-script
    bcs @idle
    lda script,x
    sta run_left
    lda script+1,x
    sta run_value
    inx
    inx
    stx script_pos
@same:
    dec run_left
    lda run_value
    sta test_joy
    rts
@idle:
    lda #$ff
    sta test_joy
    rts
run_left:   !byte 0
run_value:  !byte $ff
script_pos: !byte 0
SCRIPT_TABLE
}
test_joy:   !byte $ff
"""


def script_asm(pairs):
    rows = ["script:"]
    for n, v in pairs:
        while n > 255:
            rows.append(f"    !byte 255, ${v:02x}")
            n -= 255
        rows.append(f"    !byte {n}, ${v:02x}")
    rows.append("script_end:")
    return "\n".join(rows)


def feed(pairs):
    return TEST_FEED.replace("SCRIPT_TABLE", script_asm(pairs))


def events(log, points):
    """Parse a VICE monitor log of 'trace exec' checkpoints (with optional commands).
    points: {checkpoint number: name}. Returns dicts in log order: name, pc, a, x, y, cycle,
    and, if the command printed them, line/lcyc (from "r") and mem (bytes from "m")."""
    out = []
    lines = log.replace(chr(13), "").splitlines()
    head = re.compile(r"^#(\d+) \(Trace +exec ([0-9a-fA-F]{4})\)")
    reg = re.compile(r"^\.C:([0-9a-f]{4}) .*- A:([0-9A-Fa-f]{2}) X:([0-9A-Fa-f]{2}) Y:([0-9A-Fa-f]{2}) .* (\d+)$")
    rrow = re.compile(r"^\.;[0-9a-f]{4} (?:[0-9a-f]{2} ){6}[01]{8} +(\d+) +(\d+)")
    mrow = re.compile(r"^>C:[0-9a-f]{4}((?:  ?[0-9a-f]{2})+)")
    k = 0
    while k < len(lines):
        m = head.match(lines[k])
        k += 1
        if not m or int(m.group(1)) not in points or k >= len(lines):
            continue
        r = reg.match(lines[k])
        if not r:
            continue
        ev = {"name": points[int(m.group(1))], "pc": int(r.group(1), 16), "a": int(r.group(2), 16),
              "x": int(r.group(3), 16), "y": int(r.group(4), 16), "cycle": int(r.group(5))}
        j = k + 1
        while j < len(lines) and not head.match(lines[j]):
            rr = rrow.match(lines[j])
            if rr:
                ev["line"], ev["lcyc"] = int(rr.group(1)), int(rr.group(2))
            mm = mrow.match(lines[j])
            if mm:
                ev.setdefault("mem", []).extend(int(v, 16) for v in mm.group(1).split())
            j += 1
        out.append(ev)
    return out


def monitor_file(path, probes):
    """probes: list of (address, command or None). Checkpoints are numbered from 1 in this order."""
    txt = []
    for i, (addr, cmd) in enumerate(probes, start=1):
        txt.append(f"trace exec {addr:04x}")
        if cmd:
            txt.append(f'command {i} "{cmd}"')
    Path(path).write_text("\n".join(txt) + "\n", encoding="ascii")
