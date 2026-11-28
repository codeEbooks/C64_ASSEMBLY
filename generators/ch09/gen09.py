"""Chapter 9: the 256 screen codes in four display interpretations, the custom-character room,
register and screen-memory checks through the monitor, and a wrong VIC bank."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import STUB, build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch09"
BUILD = ED2 / "build" / "ch09"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}

CODES = r"""!cpu 6510
; codes.asm - the 256 screen codes in a 16 x 16 grid, read by the VIC-II
; in one of four ways.  Build with -DMODE=0..3:
;   0 standard characters, upper case / graphics set
;   1 standard characters, lower / upper case set
;   2 multicolor characters (color RAM 8-15)
;   3 extended background color mode
!ifndef MODE { MODE = 0 }
""" + STUB + r"""
SCREEN = $0400
COLOR  = $d800
ptr    = $fb
cptr   = $fd

start:
    lda #0
    sta $d020               ; black border
    sta $d021               ; background 0: black
    ldx #0                  ; clear the screen to spaces, color white
-   lda #$20
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$2e8,x
    lda #FG
    sta COLOR,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$2e8,x
    inx
    bne -
    lda #<(SCREEN+4*40+12)  ; grid origin: row 4, column 12
    sta ptr
    sta cptr
    lda #>(SCREEN+4*40+12)
    sta ptr+1
    lda #>(COLOR+4*40+12)
    sta cptr+1
    ldx #0                  ; X = screen code 0..255
row:
    ldy #0
col:
    txa
    sta (ptr),y
    lda #FG
    sta (cptr),y
    inx
    iny
    cpy #16
    bne col
    clc                     ; next row: +40
    lda ptr
    adc #40
    sta ptr
    sta cptr
    bcc +
    inc ptr+1
    inc cptr+1
+   cpx #0                  ; 256 codes written?
    bne row
!if MODE = 1 {
    lda #$17                ; character set 2: lower and upper case
    sta $d018
}
!if MODE = 2 {
    lda #2                  ; multicolor 1: red
    sta $d022
    lda #5                  ; multicolor 2: green
    sta $d023
    lda $d016
    ora #%00010000          ; multicolor character mode
    sta $d016
}
!if MODE = 3 {
    lda #6                  ; backgrounds 1-3 for screen-code bits 6-7
    sta $d022
    lda #12
    sta $d023
    lda #15
    sta $d024
    lda $d011
    ora #%01000000          ; extended background color mode
    sta $d011
}
hold:
    jmp hold

!if MODE = 2 { FG = 15 } else { FG = 1 }   ; 15 = multicolor cell, local color 7
"""
write_project(REPO / "codes", {"src/main.asm": '!to "build/codes.prg", cbm\n' + CODES})
names = ["upper", "lower", "multicolor", "ecm"]
for mode, nm in enumerate(names):
    d = REPO / "codes"
    (d / "build").mkdir(exist_ok=True)
    rc, msg = acme("src/main.asm", None, d, (f"-DMODE={mode}", "-o", f"build/codes_{nm}.prg", "-f", "cbm"))
    assert rc == 0, (nm, msg)
    run_vice(BUILD / f"codes_{nm}.png", cycles=5_000_000, autostart=d / f"build/codes_{nm}.prg")
# a 2 x 2 page: the grid area only, cropped from each screenshot
from PIL import Image  # noqa: E402
tiles = []
for nm in names:
    im = Image.open(BUILD / f"codes_{nm}.png").convert("L")
    x0, y0 = 32 + 12 * 8 - 8, 35 + 4 * 8 - 8
    tiles.append(im.crop((x0, y0, x0 + 16 * 8 + 16, y0 + 16 * 8 + 16)).resize((144 * 3, 144 * 3), Image.NEAREST))
w, h = tiles[0].size
page = Image.new("L", (2 * w + 24, 2 * h + 24), 255)
for i, t in enumerate(tiles):
    page.paste(t, ((i % 2) * (w + 24), (i // 2) * (h + 24)))
page.save(BUILD / "fig_codes.png", dpi=(600, 600))

# ================================================================ the room
src = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch09_vic_room/vic_room.asm").read_text(encoding="utf-8")
src = src.replace('!to "vic_room.prg", cbm', '!cpu 6510\n!to "build/vic_room.prg", cbm', 1)
assert "lda $d011\n    bmi start" in src
write_project(REPO / "vic_room", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "vic_room")
assert rc == 0, msg
VL = labels(vs)
facts["room_prg_size"] = prg.stat().st_size
mon = BUILD / "mon_room.txt"
row = 0x0400 + 40 * 6 + 10
mon.write_text(f'trace exec {VL["wait_frame"]:04x}\n'
               f'command 1 "m d011 d018"\n'
               f'trace exec {VL["wait_frame"]:04x}\ncommand 2 "m dd00 dd00"\n'
               f'trace exec {VL["wait_frame"]:04x}\ncommand 3 "m {row:04x} {row + 19:04x}"\n', encoding="ascii")
run_vice(BUILD / "room.png", cycles=6_000_000, autostart=prg, moncommands=mon, monlog=BUILD / "mon_room.log")
log = (BUILD / "mon_room.log").read_text(encoding="latin-1").replace(chr(13), "")
first = log.index("Trace  exec")
def dump(addr, n):
    out = []
    for m in re.finditer(r"^>C:([0-9a-f]{4})((?:  ?[0-9a-f]{2})+)", log[first:], re.M):
        a = int(m.group(1), 16)
        if addr <= a < addr + n:
            out += [int(x, 16) for x in m.group(2).split()[:4]]
        if len(out) >= n:
            break
    return out[:n]
vic = dump(0xD011, 8)
facts["regs"] = {"d011": f"${vic[0]:02X}", "d016": f"${vic[5]:02X}", "d018": f"${vic[7]:02X}",
                 "dd00": f"${dump(0xDD00, 1)[0]:02X}"}
facts["row0"] = dump(row, 20)
assert facts["row0"] == [1] * 20, facts["row0"]          # the top wall
assert vic[7] & 0xFE == 0x18 and (vic[5] & 0x10)
to_print(BUILD / "room.png", BUILD / "fig_room.png", scale=3)

# the wrong bank: %00 in $DD00 bits 0-1 selects bank 3, $C000-$FFFF
bad = src.replace("vic_room.prg", "wrong_bank.prg").replace(
    "    ora #%00000011        ; VIC bank 0: $0000-$3fff\n", "                          ; BUG: bits stay %00 = bank 3, $C000-$FFFF\n")
assert bad != src
write_project(REPO / "wrong_bank", {"src/main.asm": bad})
rc, msg, bprg, _ = build(REPO / "wrong_bank")
assert rc == 0, msg
run_vice(BUILD / "wrong.png", cycles=6_000_000, autostart=bprg)
side_by_side([BUILD / "room.png", BUILD / "wrong.png"], BUILD / "fig_pair.png", scale=2)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
