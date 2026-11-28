"""Chapter 1: generate every source, build it, check it, photograph it.

Nothing printed in the chapter is typed by hand:
  * border.asm / signature.asm are assembled by ACME and the DATA lines of
    the BASIC loaders are written from the assembled bytes;
  * broken_loader.bas is derived from border_loader.bas by three named faults;
  * every figure is a VICE screenshot taken by this script, and the monitor
    transcript is VICE's own monitor log.
Output: EDIZIONE_2/repo/ch01 (what the reader downloads) and
        EDIZIONE_2/build/ch01 (figures and logs for the book).
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, acme, petcat, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402

REPO = ED2 / "repo" / "ch01"
BUILD = ED2 / "build" / "ch01"
REPO.mkdir(parents=True, exist_ok=True)
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}


def write(name, text):
    (REPO / name).write_text(text, encoding="utf-8", newline="\n")
    return REPO / name


def assemble_plain(name):
    """Assemble to a plain binary (no load address) and return its bytes."""
    rc, msg = acme(name, None, REPO, ("-f", "plain", "-o", Path(name).stem + ".bin"))
    assert rc == 0, msg
    return (REPO / (Path(name).stem + ".bin")).read_bytes()


# ------------------------------------------------------------ 1. border.asm
write("border.asm", """\
; border.asm - Chapter 1: six bytes that change the border
; Assemble: acme -f plain -o border.bin border.asm
        * = $c000
start:  lda #$02        ; load the immediate value 2 into A
        sta $d020       ; store A in the border-color register
        rts             ; return to the caller
""")
border = assemble_plain("border.asm")
assert border == bytes([0xA9, 0x02, 0x8D, 0x20, 0xD0, 0x60]), border.hex()
facts["border_bytes"] = " ".join(f"{b:02X}" for b in border)


def loader(name, code, base=49152):
    data = ",".join(str(b) for b in code)
    text = (f"10 for i=0 to {len(code) - 1}:read b:poke {base}+i,b:next i\n"
            f"20 sys {base}\n"
            f"30 data {data}\n")
    write(name, text)
    rc, msg = petcat(REPO / name, REPO / (Path(name).stem + ".prg"))
    assert rc == 0, msg
    return text


border_bas = loader("border_loader.bas", border)

# ------------------------------------------------------- 2. signature.asm
write("signature.asm", """\
; signature.asm - Chapter 1: a two-register machine signature
; Assemble: acme -f plain -o signature.bin signature.asm
        * = $c000
start:  lda #$07        ; yellow
        sta $d020       ; border
        lda #$00        ; black
        sta $d021       ; background
        rts
""")
signature = assemble_plain("signature.asm")
assert len(signature) == 11
facts["signature_bytes"] = " ".join(f"{b:02X}" for b in signature)
signature_bas = loader("signature_loader.bas", signature)

# --------------------------------------------- 3. the deliberately broken loader
good = border_bas.splitlines()
broken = [good[0].replace("to 5", "to 6").replace("49152+i", "49125+i"),
          good[1],
          good[2].replace("141,32,208", "141,208,32")]
assert broken != good
write("broken_loader.bas", "\n".join(broken) + "\n")
rc, msg = petcat(REPO / "broken_loader.bas", REPO / "broken_loader.prg")
assert rc == 0, msg

# ------------------------------------------------------------- 4. palette.asm
NAMES = ["black", "white", "red", "cyan", "purple", "green", "blue", "yellow", "orange",
         "brown", "light red", "dark grey", "grey", "light green", "light blue", "light grey"]
ROW0, COL0 = 4, 4
rows = [0x0400 + 40 * (ROW0 + i) + COL0 for i in range(16)]
crow = [0xD800 + 40 * (ROW0 + i) + COL0 for i in range(16)]
names = "\n".join(f'        !scr "{i:>2} {n:<12}"' for i, n in enumerate(NAMES))
lo = lambda v: ",".join(f"${x & 0xFF:02x}" for x in v)  # noqa: E731
hi = lambda v: ",".join(f"${x >> 8:02x}" for x in v)  # noqa: E731
write("palette.asm", f"""\
; palette.asm - Chapter 1: the sixteen colors, each with its number
; Assemble: acme palette.asm   (writes palette.prg, load and RUN)
; Screen text is written in lower case: ACME's !scr keeps the case you type,
; and upper-case letters become graphics characters (see Where it breaks).
!to "palette.prg", cbm
        * = $0801
        !word basic_end, 10     ; BASIC line 10: SYS 2061
        !byte $9e
        !text "2061"
        !byte 0
basic_end:
        !word 0

SCREEN_PTR = $fb                ; two zero-page pointers, free while
COLOR_PTR  = $fd                ; the program owns the machine
NAME_PTR   = $f7
NAME_LEN   = 15
BAR_FIRST  = 16                 ; bar occupies columns COL0+16..COL0+31
BAR_LAST   = 31

start:  lda #0
        sta $d020               ; black border
        sta $d021               ; black background
        jsr $e544               ; KERNAL: clear the screen
        ldx #0
entry:  stx index
        lda row_lo,x
        sta SCREEN_PTR
        lda row_hi,x
        sta SCREEN_PTR+1
        lda col_lo,x
        sta COLOR_PTR
        lda col_hi,x
        sta COLOR_PTR+1
        lda name_lo,x
        sta NAME_PTR
        lda name_hi,x
        sta NAME_PTR+1
        ldy #NAME_LEN-1
name:   lda (NAME_PTR),y        ; label text, white
        sta (SCREEN_PTR),y
        lda #1
        sta (COLOR_PTR),y
        dey
        bpl name
        ldy #BAR_LAST
bar:    lda #$a0                ; reverse-video space: a solid cell
        sta (SCREEN_PTR),y
        lda index               ; color number = entry number
        sta (COLOR_PTR),y
        dey
        cpy #BAR_FIRST
        bcs bar
        ldx index
        inx
        cpx #16
        bne entry
hold:   jmp hold                ; keep the picture on screen

index:  !byte 0
row_lo: !byte {lo(rows)}
row_hi: !byte {hi(rows)}
col_lo: !byte {lo(crow)}
col_hi: !byte {hi(crow)}
name_lo: !byte {",".join(f"<(names+{NAME}*{i})" for i, NAME in [(i, 15) for i in range(16)])}
name_hi: !byte {",".join(f">(names+{NAME}*{i})" for i, NAME in [(i, 15) for i in range(16)])}
names:
{names}
""")
rc, msg = acme("palette.asm", None, REPO)
assert rc == 0, msg
facts["palette_size"] = (REPO / "palette.prg").stat().st_size

# ---------------------------------------------------------------- 5. figures
def kb(bas_text):
    return bas_text.replace("\r", "")


shots = {}
# typed loader + RUN
ok = run_vice(BUILD / "typed_border.png", cycles=12_000_000, keybuf=kb(border_bas) + "run\n")
shots["typed_border"] = ok
# patches
ok = run_vice(BUILD / "patch_operand.png", cycles=16_000_000,
              keybuf=kb(border_bas) + "run\npoke 49153,5\nsys 49152\n")
shots["patch_operand"] = ok
ok = run_vice(BUILD / "patch_dest.png", cycles=20_000_000,
              keybuf=kb(border_bas) + "run\npoke 49153,5\nsys 49152\npoke 49155,33\nsys 49152\n")
shots["patch_dest"] = ok
# broken loader
ok = run_vice(BUILD / "broken.png", cycles=12_000_000,
              keybuf="\n".join(broken) + "\nrun\n")
shots["broken"] = ok
# signature
ok = run_vice(BUILD / "signature.png", cycles=14_000_000, keybuf=kb(signature_bas) + "run\n")
shots["signature"] = ok
# palette
ok = run_vice(BUILD / "palette.png", cycles=6_000_000, autostart=REPO / "palette.prg")
shots["palette"] = ok
# monitor transcript at the RTS, after the loader has run
mon = BUILD / "mon_border.txt"
mon.write_text('trace exec c005\ncommand 1 "m c000 c005"\n'
               'trace exec c005\ncommand 2 "d c000 c005"\n'
               'trace exec c005\ncommand 3 "r"\n', encoding="ascii")
write("monitor_commands.txt", "m c000 c005\nd c000 c005\nr\n")
ok = run_vice(None, cycles=8_000_000, autostart=REPO / "border_loader.prg",
              moncommands=mon, monlog=BUILD / "mon_border.log")
log = (BUILD / "mon_border.log").read_text(encoding="latin-1")
first = log.index("#1 (Trace  exec c005)")
second = log.index("#1 (Trace  exec c005)", first + 1) if log.count("#1 (Trace  exec c005)") > 1 else len(log)
excerpt = [l for l in log[first:second].splitlines()
           if not l.startswith(("#", "Executing")) and l.strip()]
excerpt = [l.split("  ")[0] + "  " + "  ".join(l.split("  ")[1:]).rstrip() if l.startswith(">") else l
           for l in excerpt]
(BUILD / "mon_border_excerpt.txt").write_text("\n".join(excerpt) + "\n", encoding="utf-8")
assert any("LDA #$02" in l for l in excerpt) and any("STA $D020" in l for l in excerpt)
shots["monitor"] = True

# determinism: repeat one capture and compare
run_vice(BUILD / "typed_border_2.png", cycles=12_000_000, keybuf=kb(border_bas) + "run\n")
facts["deterministic"] = (BUILD / "typed_border.png").read_bytes() == (BUILD / "typed_border_2.png").read_bytes()
(BUILD / "typed_border_2.png").unlink()

# print versions (grey levels, integer scaling, border kept: it is the subject)
FULL = None
for n in ("typed_border", "broken", "signature"):
    to_print(BUILD / f"{n}.png", BUILD / f"fig_{n}.png", scale=3, crop=FULL)
to_print(BUILD / "palette.png", BUILD / "fig_palette.png", scale=3)
side_by_side([BUILD / "patch_operand.png", BUILD / "patch_dest.png"], BUILD / "fig_patches.png", scale=2, crop=None)
for p in BUILD.glob("fig_*.png"):
    pass
facts["shots"] = shots
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
