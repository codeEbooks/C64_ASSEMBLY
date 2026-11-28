"""Find count-down loops whose closing BNE/BEQ/BPL/BMI may read a flag that is not the counter's.
A loop is: label ... DEX/DEY/INX/INY ... instruction that sets N/Z ... Bxx label (backwards).
Reports loops where the last N/Z-setting instruction before the branch is not the counter update or a compare."""
import re, sys
from pathlib import Path
NZ = set("lda ldx ldy and ora eor adc sbc asl lsr rol ror inc dec inx iny dex dey tax tay txa tya tsx pla bit cmp cpx cpy".split())
def scan(path):
    lines = Path(path).read_text(encoding="utf-8", errors="replace").splitlines()
    labels = {}
    for i, l in enumerate(lines):
        m = re.match(r"^([A-Za-z_@][\w]*):", l)
        if m: labels[m.group(1)] = i
    out = []
    for i, l in enumerate(lines):
        m = re.match(r"\s+(bne|beq|bpl|bmi)\s+([A-Za-z_@][\w]*)\s*(;.*)?$", l)
        if not m or m.group(2) not in labels or labels[m.group(2)] >= i: continue
        body = lines[labels[m.group(2)]:i]
        ops = [re.match(r"\s+([a-z]{3})\b", b.lower()) for b in body]
        ops = [o.group(1) for o in ops if o]
        if not any(o in ("dex", "dey", "inx", "iny") for o in ops): continue
        last = next((o for o in reversed(ops) if o in NZ), None)
        if last not in ("dex", "dey", "inx", "iny", "cmp", "cpx", "cpy"):
            out.append((i + 1, m.group(1), m.group(2), last))
    return out
if __name__ == "__main__":
    for p in sys.argv[1:]:
        for r in scan(p): print(p, *r)
