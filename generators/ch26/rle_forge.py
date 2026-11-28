"""RLE Forge host-side packer (chapter 26, second edition).

Format "RLE1":
  header (11 bytes): 'R' 'L' 'E' '1', version 1, packed size (16-bit, bytes after the header),
                     expanded size (16-bit, 1000), XOR of the expanded bytes, reserved 0
  packets:  n (1-255), value       repeat value n times
            0, n (1-255), n bytes   n literal bytes
            0, 0                    invalid, never emitted

encode() is canonical: runs of 3 or more become run packets, everything else is gathered into
literal packets. decode() is the reference decoder with the same two budgets as the 6510 one.
Usage as a module: make_assets() returns the screens, the packed streams and the include text.
"""

MAGIC = b"RLE1"
VERSION = 1


def encode(data):
    out, lit, i = bytearray(), bytearray(), 0

    def flush():
        while lit:
            chunk = lit[:255]
            out.extend([0, len(chunk)])
            out.extend(chunk)
            del lit[:255]
    while i < len(data):
        j = i
        while j < len(data) and data[j] == data[i] and j - i < 255:
            j += 1
        if j - i >= 3:
            flush()
            out.extend([j - i, data[i]])
            i = j
        else:
            lit.append(data[i])
            i += 1
    flush()
    return bytes(out)


class DecodeError(Exception):
    def __init__(self, code):
        super().__init__(f"${code:02X}")
        self.code = code


ERR_HEADER, ERR_TOKEN, ERR_OUTPUT, ERR_INPUT, ERR_CHECKSUM = 0xF1, 0xF2, 0xF3, 0xF4, 0xF5


def header(packed, raw):
    x = 0
    for v in raw:
        x ^= v
    return MAGIC + bytes([VERSION, len(packed) & 255, len(packed) >> 8, len(raw) & 255, len(raw) >> 8, x, 0])


def decode(stream, out_size=1000):
    """Reference decoder: returns the expanded bytes or raises DecodeError(code)."""
    if stream[:4] != MAGIC or stream[4] != VERSION:
        raise DecodeError(ERR_HEADER)
    packed_left = stream[5] | stream[6] << 8
    if (stream[7] | stream[8] << 8) != out_size or stream[10] != 0:
        raise DecodeError(ERR_HEADER)
    expected = stream[9]
    src, out = 11, bytearray()

    def read():
        nonlocal src, packed_left
        if packed_left == 0:
            raise DecodeError(ERR_INPUT)
        v = stream[src] if src < len(stream) else 0
        src += 1
        packed_left -= 1
        return v

    def write(v):
        if len(out) >= out_size:
            raise DecodeError(ERR_OUTPUT)
        out.append(v)
    while len(out) < out_size:
        c = read()
        if c:
            v = read()
            for _ in range(c):
                write(v)
        else:
            n = read()
            if n == 0:
                raise DecodeError(ERR_TOKEN)
            for _ in range(n):
                write(read())
    if packed_left:
        raise DecodeError(ERR_OUTPUT)
    x = 0
    for v in out:
        x ^= v
    if x != expected:
        raise DecodeError(ERR_CHECKSUM)
    return bytes(out)


def scr(text):
    """ASCII to screen codes for the default (upper case) character set."""
    out = []
    for ch in text.lower():
        if "a" <= ch <= "z":
            out.append(ord(ch) - 96)
        elif ch == "@":
            out.append(0)
        else:
            out.append(ord(ch))
    return out


STATUS = "live:- err:00 pk:000" + " " * 9 + "ok:00 f:00 "
CONTROLS = "left:a  right:b  fire:broken  stop:exit".ljust(40)
assert len(STATUS) == 40 and len(CONTROLS) == 40


def screen(rows):
    s = []
    for r in range(25):
        line = rows.get(r, "")
        s += scr(line.ljust(40)[:40]) if isinstance(line, str) else list(line)
    return bytes(s)


def asset_a():
    """Large uniform areas: compresses well."""
    rows = {0: "rle forge / asset a: wide open spaces", 23: STATUS, 24: CONTROLS}
    for r in range(3, 21):
        rows[r] = [0x20] * 4 + [0xA0] * (32 if r in (3, 20) else 1) + ([] if r in (3, 20) else [0x20] * 30 + [0xA0])
        rows[r] = (rows[r] + [0x20] * 40)[:40]
    rows[10] = ([0x20] * 4 + [0xA0] + [0x20] * 8 + scr("a quiet sky") + [0x20] * 11 + [0xA0] + [0x20] * 40)[:40]
    rows[15] = ([0x20] * 4 + [0xA0] + [0x20] * 3 + [0x66] * 24 + [0x20] * 3 + [0xA0] + [0x20] * 40)[:40]
    return screen(rows)


def asset_b():
    """Fine detail and text: compresses poorly."""
    rows = {0: "rle forge / asset b: busy detail", 23: STATUS, 24: CONTROLS}
    for r in range(3, 21):
        rows[r] = [(0x4D if (r + c) % 2 else 0x4E) if c % 7 else 0x20 for c in range(40)]
    rows[11] = scr("  every second character is different    ")[:40]
    return screen(rows)


def make_assets():
    a, b = asset_a(), asset_b()
    pa, pb = encode(a), encode(b)
    assert decode(header(pa, a) + pa) == a and decode(header(pb, b) + pb) == b
    sa, sb = header(pa, a) + pa, header(pb, b) + pb
    broken = sb[:11 + len(pb) // 2]                         # truncated stream, header unchanged
    broken = broken[:5] + bytes([len(pb) // 2 & 255, len(pb) // 2 >> 8]) + broken[7:]   # header agrees
    return {"a": (a, sa), "b": (b, sb), "bad": (None, broken)}


def adversarial(sa):
    """Hostile streams derived from a valid one, with the error each must produce."""
    body = sa[11:]
    raw_len = 1000
    cases = []
    cases.append(("bad magic", b"RLE2" + sa[4:], ERR_HEADER))
    cases.append(("bad version", sa[:4] + bytes([2]) + sa[5:], ERR_HEADER))
    cases.append(("wrong output size", sa[:7] + bytes([0xE7, 0x03]) + sa[9:], ERR_HEADER))
    z = bytes([0, 0])
    cases.append(("zero literal", sa[:5] + bytes([len(z) + len(body) & 255, len(z) + len(body) >> 8]) + sa[7:11]
                  + z + body, ERR_TOKEN))
    over = bytes([255, 0x20]) * 5
    cases.append(("runs past the end", sa[:5] + bytes([len(over) & 255, len(over) >> 8]) + sa[7:11] + over,
                  ERR_OUTPUT))
    cases.append(("trailing bytes", sa[:5] + bytes([len(body) + 2 & 255, len(body) + 2 >> 8]) + sa[7:11]
                  + body + bytes([3, 0x20]), ERR_OUTPUT))
    cases.append(("truncated", sa[:5] + bytes([len(body) - 10 & 255, len(body) - 10 >> 8]) + sa[7:11] + body[:-10],
                  ERR_INPUT))
    bad = bytearray(sa)
    bad[9] ^= 0x55
    cases.append(("wrong checksum", bytes(bad), ERR_CHECKSUM))
    for name, s, code in cases:
        try:
            decode(s, raw_len)
            got = None
        except DecodeError as e:
            got = e.code
        assert got == code, (name, got, code)
    return cases


def acme_bytes(label, data):
    rows = [f"{label}:"]
    for i in range(0, len(data), 16):
        rows.append("    !byte " + ",".join(f"${v:02x}" for v in data[i:i + 16]))
    return "\n".join(rows)


def include(assets, adv=None):
    txt = ["; Generated by rle_forge.py. Do not edit: run the packer again.",
           f"; asset a: {len(assets['a'][1]) - 11} packed bytes for 1000; asset b: {len(assets['b'][1]) - 11}"]
    for k in ("a", "b", "bad"):
        txt.append(acme_bytes(f"asset_{k}", assets[k][1]))
    if adv:
        txt.append("!ifdef TEST {")
        for i, (name, s, code) in enumerate(adv):
            txt.append(f"; {name}: must fail with ${code:02x}")
            txt.append(acme_bytes(f"adversarial_{i}", s))
        txt.append("}")
    return "\n".join(txt) + "\n"


if __name__ == "__main__":
    A = make_assets()
    for k in ("a", "b"):
        print(k, len(A[k][1]) - 11, "packed bytes for 1000")
