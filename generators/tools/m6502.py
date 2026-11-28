"""A small, independent model of the documented NMOS 6502/6510 instruction set.

Written from the MOS datasheet tables (opcodes, flags, base cycles and the
+1 for page crossing / taken branches), *not* from VICE.  The book uses it as
the independent check for every measurement made in the emulator: when the
model and VICE agree on registers, flags and cycles, the printed tables can
be trusted.  No decimal mode, no undocumented opcodes, no interrupts.
"""

# mode: (operand bytes)
MODES = {"imp": 0, "acc": 0, "imm": 1, "zp": 1, "zpx": 1, "zpy": 1, "abs": 2, "abx": 2,
         "aby": 2, "ind": 2, "izx": 1, "izy": 1, "rel": 1}

# (mnemonic, mode, cycles, page_penalty)
OPS = {}


def _add(mn, table):
    for mode, (op, cyc, *pen) in table.items():
        OPS[op] = (mn, mode, cyc, bool(pen and pen[0]))


_read = lambda base: {  # noqa: E731  standard read group (ORA AND EOR ADC LDA CMP SBC)
    "imm": (base + 0x09, 2), "zp": (base + 0x05, 3), "zpx": (base + 0x15, 4), "abs": (base + 0x0D, 4),
    "abx": (base + 0x1D, 4, 1), "aby": (base + 0x19, 4, 1), "izx": (base + 0x01, 6), "izy": (base + 0x11, 5, 1)}
for mn, base in (("ORA", 0x00), ("AND", 0x20), ("EOR", 0x40), ("ADC", 0x60), ("LDA", 0xA0),
                 ("CMP", 0xC0), ("SBC", 0xE0)):
    _add(mn, _read(base))
_add("STA", {"zp": (0x85, 3), "zpx": (0x95, 4), "abs": (0x8D, 4), "abx": (0x9D, 5), "aby": (0x99, 5),
             "izx": (0x81, 6), "izy": (0x91, 6)})
_add("LDX", {"imm": (0xA2, 2), "zp": (0xA6, 3), "zpy": (0xB6, 4), "abs": (0xAE, 4), "aby": (0xBE, 4, 1)})
_add("LDY", {"imm": (0xA0, 2), "zp": (0xA4, 3), "zpx": (0xB4, 4), "abs": (0xAC, 4), "abx": (0xBC, 4, 1)})
_add("STX", {"zp": (0x86, 3), "zpy": (0x96, 4), "abs": (0x8E, 4)})
_add("STY", {"zp": (0x84, 3), "zpx": (0x94, 4), "abs": (0x8C, 4)})
_add("CPX", {"imm": (0xE0, 2), "zp": (0xE4, 3), "abs": (0xEC, 4)})
_add("CPY", {"imm": (0xC0, 2), "zp": (0xC4, 3), "abs": (0xCC, 4)})
_add("BIT", {"zp": (0x24, 3), "abs": (0x2C, 4)})
for mn, base in (("ASL", 0x00), ("ROL", 0x20), ("LSR", 0x40), ("ROR", 0x60)):
    _add(mn, {"acc": (base + 0x0A, 2), "zp": (base + 0x06, 5), "zpx": (base + 0x16, 6),
              "abs": (base + 0x0E, 6), "abx": (base + 0x1E, 7)})
_add("INC", {"zp": (0xE6, 5), "zpx": (0xF6, 6), "abs": (0xEE, 6), "abx": (0xFE, 7)})
_add("DEC", {"zp": (0xC6, 5), "zpx": (0xD6, 6), "abs": (0xCE, 6), "abx": (0xDE, 7)})
for mn, op in (("BPL", 0x10), ("BMI", 0x30), ("BVC", 0x50), ("BVS", 0x70), ("BCC", 0x90),
               ("BCS", 0xB0), ("BNE", 0xD0), ("BEQ", 0xF0)):
    _add(mn, {"rel": (op, 2)})
for mn, op, cyc in (("CLC", 0x18, 2), ("SEC", 0x38, 2), ("CLI", 0x58, 2), ("SEI", 0x78, 2),
                    ("CLV", 0xB8, 2), ("CLD", 0xD8, 2), ("SED", 0xF8, 2), ("INX", 0xE8, 2),
                    ("INY", 0xC8, 2), ("DEX", 0xCA, 2), ("DEY", 0x88, 2), ("TAX", 0xAA, 2),
                    ("TXA", 0x8A, 2), ("TAY", 0xA8, 2), ("TYA", 0x98, 2), ("TSX", 0xBA, 2),
                    ("TXS", 0x9A, 2), ("PHA", 0x48, 3), ("PHP", 0x08, 3), ("PLA", 0x68, 4),
                    ("PLP", 0x28, 4), ("NOP", 0xEA, 2), ("RTS", 0x60, 6), ("RTI", 0x40, 6)):
    _add(mn, {"imp": (op, cyc)})
_add("JMP", {"abs": (0x4C, 3), "ind": (0x6C, 5)})
_add("JSR", {"abs": (0x20, 6)})

FLAG = {"N": 0x80, "V": 0x40, "B": 0x10, "D": 0x08, "I": 0x04, "Z": 0x02, "C": 0x01}


class CPU:
    def __init__(self, mem, pc, a=0, x=0, y=0, sp=0xFF, p=0x20):
        self.m = bytearray(mem)
        self.pc, self.a, self.x, self.y, self.sp, self.p = pc, a, x, y, sp, p | 0x20
        self.cycles = 0

    # flags ---------------------------------------------------------------
    def f(self, name):
        return 1 if self.p & FLAG[name] else 0

    def setf(self, name, v):
        self.p = (self.p | FLAG[name]) if v else (self.p & ~FLAG[name] & 0xFF)

    def nz(self, v):
        self.setf("Z", v == 0)
        self.setf("N", v & 0x80)
        return v

    # memory --------------------------------------------------------------
    def rd(self, a):
        return self.m[a & 0xFFFF]

    def wr(self, a, v):
        self.m[a & 0xFFFF] = v & 0xFF

    def w16(self, a, zp=False):
        hi = ((a & 0xFF00) | ((a + 1) & 0xFF)) if zp else a + 1
        return self.rd(a) | (self.rd(hi) << 8)

    def push(self, v):
        self.wr(0x100 | self.sp, v)
        self.sp = (self.sp - 1) & 0xFF

    def pull(self):
        self.sp = (self.sp + 1) & 0xFF
        return self.rd(0x100 | self.sp)

    # execution -----------------------------------------------------------
    def step(self):
        op = self.rd(self.pc)
        mn, mode, cyc, pen = OPS[op]
        n = MODES[mode]
        lo = self.rd(self.pc + 1)
        w = lo | (self.rd(self.pc + 2) << 8)
        nxt = (self.pc + 1 + n) & 0xFFFF
        ea, crossed = None, False
        if mode == "zp":
            ea = lo
        elif mode == "zpx":
            ea = (lo + self.x) & 0xFF
        elif mode == "zpy":
            ea = (lo + self.y) & 0xFF
        elif mode == "abs":
            ea = w
        elif mode in ("abx", "aby"):
            idx = self.x if mode == "abx" else self.y
            ea = (w + idx) & 0xFFFF
            crossed = (ea & 0xFF00) != (w & 0xFF00)
        elif mode == "izx":
            ea = self.w16((lo + self.x) & 0xFF, zp=True)
        elif mode == "izy":
            base = self.w16(lo, zp=True)
            ea = (base + self.y) & 0xFFFF
            crossed = (ea & 0xFF00) != (base & 0xFF00)
        elif mode == "ind":
            ea = self.w16(w, zp=True)        # NMOS bug: no carry into the high byte
        val = lo if mode == "imm" else (self.rd(ea) if ea is not None and mn not in
                                         ("STA", "STX", "STY", "JMP", "JSR") else None)
        self.cycles += cyc + (1 if pen and crossed else 0)
        self.last = {"mn": mn, "mode": mode, "ea": ea, "crossed": crossed}
        self.pc = nxt
        a = self.a
        if mn == "LDA": self.a = self.nz(val)
        elif mn == "LDX": self.x = self.nz(val)
        elif mn == "LDY": self.y = self.nz(val)
        elif mn == "STA": self.wr(ea, self.a)
        elif mn == "STX": self.wr(ea, self.x)
        elif mn == "STY": self.wr(ea, self.y)
        elif mn == "ADC":
            s = a + val + self.f("C")
            self.setf("C", s > 0xFF)
            self.setf("V", (~(a ^ val) & (a ^ s)) & 0x80)
            self.a = self.nz(s & 0xFF)
        elif mn == "SBC":
            s = a - val - (1 - self.f("C"))
            self.setf("C", s >= 0)
            self.setf("V", ((a ^ val) & (a ^ s)) & 0x80)
            self.a = self.nz(s & 0xFF)
        elif mn in ("CMP", "CPX", "CPY"):
            r = {"CMP": self.a, "CPX": self.x, "CPY": self.y}[mn]
            self.setf("C", r >= val)
            self.nz((r - val) & 0xFF)
        elif mn == "AND": self.a = self.nz(a & val)
        elif mn == "ORA": self.a = self.nz(a | val)
        elif mn == "EOR": self.a = self.nz(a ^ val)
        elif mn == "BIT":
            self.setf("Z", (a & val) == 0)
            self.setf("N", val & 0x80)
            self.setf("V", val & 0x40)
        elif mn in ("ASL", "LSR", "ROL", "ROR"):
            v = self.a if mode == "acc" else val
            c = self.f("C")
            if mn == "ASL": self.setf("C", v & 0x80); v = (v << 1) & 0xFF
            elif mn == "LSR": self.setf("C", v & 1); v >>= 1
            elif mn == "ROL": self.setf("C", v & 0x80); v = ((v << 1) | c) & 0xFF
            else: self.setf("C", v & 1); v = (v >> 1) | (c << 7)
            self.nz(v)
            if mode == "acc": self.a = v
            else: self.wr(ea, v)
        elif mn in ("INC", "DEC"):
            self.wr(ea, self.nz((val + (1 if mn == "INC" else -1)) & 0xFF))
        elif mn in ("INX", "DEX"): self.x = self.nz((self.x + (1 if mn == "INX" else -1)) & 0xFF)
        elif mn in ("INY", "DEY"): self.y = self.nz((self.y + (1 if mn == "INY" else -1)) & 0xFF)
        elif mn == "TAX": self.x = self.nz(a)
        elif mn == "TAY": self.y = self.nz(a)
        elif mn == "TXA": self.a = self.nz(self.x)
        elif mn == "TYA": self.a = self.nz(self.y)
        elif mn == "TSX": self.x = self.nz(self.sp)
        elif mn == "TXS": self.sp = self.x
        elif mn == "PHA": self.push(a)
        elif mn == "PHP": self.push(self.p | 0x30)
        elif mn == "PLA": self.a = self.nz(self.pull())
        elif mn == "PLP": self.p = (self.pull() & 0xEF) | 0x20
        elif mn in ("CLC", "SEC"): self.setf("C", mn == "SEC")
        elif mn in ("CLI", "SEI"): self.setf("I", mn == "SEI")
        elif mn in ("CLD", "SED"): self.setf("D", mn == "SED")
        elif mn == "CLV": self.setf("V", 0)
        elif mn == "JMP": self.pc = ea
        elif mn == "JSR":
            ret = (nxt - 1) & 0xFFFF
            self.push(ret >> 8); self.push(ret & 0xFF); self.pc = ea
        elif mn == "RTS": self.pc = ((self.pull() | (self.pull() << 8)) + 1) & 0xFFFF
        elif mn.startswith("B") and mode == "rel":
            cond = {"BPL": not self.f("N"), "BMI": self.f("N"), "BVC": not self.f("V"),
                    "BVS": self.f("V"), "BCC": not self.f("C"), "BCS": self.f("C"),
                    "BNE": not self.f("Z"), "BEQ": self.f("Z")}[mn]
            if cond:
                tgt = (nxt + (lo - 256 if lo & 0x80 else lo)) & 0xFFFF
                self.cycles += 1 + (1 if (tgt & 0xFF00) != (nxt & 0xFF00) else 0)
                self.last["crossed"] = (tgt & 0xFF00) != (nxt & 0xFF00)
                self.last["taken"] = True
                self.pc = tgt
            else:
                self.last["taken"] = False
        elif mn == "NOP": pass
        else:
            raise NotImplementedError(mn)
        return self.last

    def flags_str(self):
        return "".join(c if self.p & FLAG[c] else "." for c in "NV") + "-" + \
               "".join(c if self.p & FLAG[c] else "." for c in "BDIZC")
