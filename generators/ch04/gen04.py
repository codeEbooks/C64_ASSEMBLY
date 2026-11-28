"""Chapter 4: arithmetic/bit lab (traced in VICE, checked by the model), score panel, broken carry."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, run_vice  # noqa: E402
from figures import to_print  # noqa: E402
from lablib import LAB_PRELUDE, STUB, build, run_lab, write_project, labels  # noqa: E402

REPO = ED2 / "repo" / "ch04"
BUILD = ED2 / "build" / "ch04"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}

LAB = '!cpu 6510\n!to "build/lab04.prg", cbm\n' + LAB_PRELUDE + r"""
lab:
    cld
; ---- 4.2 one-byte addition ----------------------------------------
ex_add8:
    clc
    lda #$c8                ; 200
    adc #$64                ; +100 = 300: A=$2C, C=1
; ---- 4.3 sixteen-bit addition: pos = $12E8 + $0125 -----------------
ex_add16:
    clc
    lda pos_lo
    adc delta_lo
    sta pos_lo
    lda pos_hi
    adc delta_hi
    sta pos_hi
; ---- 4.4 saturating decrement, tried with energy = 3 and energy = 0
ex_sat:
    lda #3
    sta energy
    jsr lose_one
    lda #0
    sta energy
    jsr lose_one
    jmp ex_sub16
lose_one:
    sec
    lda energy
    sbc #1
    bcc already_empty       ; C=0: a borrow, the result would wrap
    sta energy
already_empty:
    rts
; ---- 4.4 sixteen-bit subtraction: timer = $0200 - $0001 ------------
ex_sub16:
    sec
    lda timer_lo
    sbc elapsed_lo
    sta timer_lo
    lda timer_hi
    sbc elapsed_hi
    sta timer_hi
; ---- 4.5 carry versus overflow -------------------------------------
ex_cv:
    clc
    lda #$7f
    adc #$01                ; signed +127+1: V=1, C=0
    clc
    lda #$ff
    adc #$01                ; unsigned 255+1: C=1, V=0
; ---- 4.6 sixteen-bit counter with INC -------------------------------
ex_inc16:
    inc frame_lo            ; $FF -> $00, Z=1
    bne frame_ready
    inc frame_hi            ; $00 -> $01
frame_ready:
; ---- 4.7 shifts ---------------------------------------------------
ex_shift:
    lda #$4b                ; %01001011
    asl                     ; A=$96, C=0
    lsr                     ; A=$4B, C=0
    lda #$81
    asl                     ; A=$02, C=1
; ---- 4.8 sixteen-bit shifts through carry -------------------------
ex_rot16:
    clc
    rol value_lo            ; $C3A5 << 1
    rol value_hi
    clc
    ror value_hi            ; and back >> 1
    ror value_lo
; ---- 4.9-4.11 masks ------------------------------------------------
ex_mask:
    lda player_bits         ; %00000101: ALIVE + POWER
    and #POWER
    lda player_bits
    ora #SHIELD             ; set bit 1
    eor #FLASH              ; toggle bit 7
    and #%11111101          ; clear bit 1
    sta player_bits
    lda #SHIELD
    bit player_bits         ; Z=1: shield off; N=bit 7, V=bit 6 of memory
; ---- 4.17 a sixteen-pass delay ------------------------------------
ex_delay:
    ldx #16
delay_loop:
    dex
    bne delay_loop
; ---- Exercise 4.1: the carry table ---------------------------------
ex_table:
    clc
    lda #$00
    adc #$00
    clc
    lda #$7f
    adc #$01
    clc
    lda #$80
    adc #$80
    clc
    lda #$ff
    adc #$01
    clc
    lda #$ff
    adc #$ff
lab_end:
    rts

ALIVE  = %00000001
SHIELD = %00000010
POWER  = %00000100
FLASH  = %10000000
pos_lo:      !byte $e8
pos_hi:      !byte $12
delta_lo:    !byte $25
delta_hi:    !byte $01
energy:      !byte 0
timer_lo:    !byte $00
timer_hi:    !byte $02
elapsed_lo:  !byte $01
elapsed_hi:  !byte $00
frame_lo:    !byte $ff
frame_hi:    !byte $00
value_lo:    !byte $a5
value_hi:    !byte $c3
player_bits: !byte %00000101
"""
write_project(REPO / "lab", {"src/main.asm": LAB})
lab, n, L, cpu = run_lab(REPO / "lab", BUILD)
facts["lab_instructions"] = n
mem = cpu.m
facts["after"] = {k: mem[L[k]] for k in ("pos_lo", "pos_hi", "energy", "timer_lo", "timer_hi",
                                        "frame_lo", "frame_hi", "value_lo", "value_hi", "player_bits")}
assert (facts["after"]["pos_hi"], facts["after"]["pos_lo"]) == (0x14, 0x0D)
delay = [m for m in lab["ex_delay"]]
facts["delay_cycles"] = sum(m["cycles"] for m in delay)
facts["delay_branch_crossed"] = any(m["crossed"] for m in delay if m["text"].startswith("BNE"))

# ================================================================ score panel
CONST = """\
; src/constants.asm - score panel
SCREEN     = $0400
COLOR_RAM  = $d800
HUD_LEN    = 25
SCORE_X    = 6
FLAGS_X    = 17
ALIVE      = %00000001
SHIELD     = %00000010
POWER      = %00000100
"""
MAIN = """\
!cpu 6510
!to "build/score_panel.prg", cbm
!source "src/constants.asm"

""" + STUB + """
start:
    cld
    lda #$e8                ; score = $12E8
    sta score_lo
    lda #$12
    sta score_hi
    lda #ALIVE|SHIELD|POWER ; = %00000111
    sta player_bits
    jsr add_score
    jsr draw_labels
    ldx #SCORE_X
    lda score_hi
    jsr draw_hex_byte
    lda score_lo
    jsr draw_hex_byte
    ldx #FLAGS_X
    lda player_bits
    jsr draw_bits
    rts

; score = score + $0125
add_score:
    clc
    lda score_lo
    adc #$25
    sta score_lo
    lda score_hi
    adc #$01                ; adds the carry from the low byte too
    sta score_hi
    rts

draw_labels:
    ldx #0
label_loop:
    lda hud_chars,x
    sta SCREEN,x
    lda #1                  ; white
    sta COLOR_RAM,x
    inx
    cpx #HUD_LEN
    bne label_loop
    rts

; in: A=byte, X=screen column.  out: X+2.  clobbers A, Y
draw_hex_byte:
    pha
    lsr
    lsr
    lsr
    lsr
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    pla
    and #$0f
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    rts

; in: A=flags, X=screen column.  out: X+8.  clobbers A, Y, C
draw_bits:
    sta bit_work
    ldy #8
bit_loop:
    asl bit_work            ; next bit, most significant first, into C
    lda #$30                ; screen code of 0
    bcc bit_is_zero
    lda #$31                ; screen code of 1
bit_is_zero:
    sta SCREEN,x
    inx
    dey
    bne bit_loop
    rts

hud_chars:                  ; "score:0000 flags:00000000" as screen codes
    !scr "score:0000 flags:00000000"
hex_chars:
    !scr "0123456789abcdef"
score_lo:    !byte 0
score_hi:    !byte 0
player_bits: !byte 0
bit_work:    !byte 0
"""
write_project(REPO / "score_panel", {"src/constants.asm": CONST, "src/main.asm": MAIN})
rc, msg, prg, vs = build(REPO / "score_panel")
assert rc == 0, msg
SL = labels(vs)
mon = BUILD / "mon_panel.txt"
mon.write_text(f'trace exec {SL["start"] + 0:04x}\ncommand 1 "x"\n', encoding="ascii")
# read the screen row back after the program has returned
mon.write_text("", encoding="ascii")
run_vice(BUILD / "panel.png", cycles=8_000_000, autostart=prg)
# screen check through the monitor: dump row 0 when the final RTS of start executes
rts_addr = SL["add_score"] - 1
mon.write_text(f'trace exec {rts_addr:04x}\ncommand 1 "m 0400 0418"\n', encoding="ascii")
run_vice(None, cycles=8_000_000, autostart=prg, moncommands=mon, monlog=BUILD / "mon_panel.log")
plog = (BUILD / "mon_panel.log").read_text(encoding="latin-1")
row = re.findall(r">C:04[0-9a-f]{2}((?:  ?[0-9a-f]{2})+)", plog)
bytes_row = [int(x, 16) for chunk in row for x in chunk.split()][:25]


def scr2txt(b):
    return "".join(chr(c + 64) if 1 <= c <= 26 else chr(c) for c in b)


facts["panel_row"] = scr2txt(bytes_row)
assert facts["panel_row"] == "SCORE:140D FLAGS:00000111", facts["panel_row"]
facts["panel_size"] = prg.stat().st_size

# the broken carry: CLC before the high byte as well
write_project(REPO / "broken_carry", {"src/constants.asm": CONST, "src/main.asm": MAIN.replace(
    "score_panel.prg", "broken.prg").replace(
    "    lda score_hi\n    adc #$01                ; adds the carry from the low byte too\n",
    "    lda score_hi\n    clc                     ; BUG: throws away the carry of the low byte\n    adc #$01\n")})
rc, msg, bprg, _ = build(REPO / "broken_carry")
assert rc == 0, msg
run_vice(BUILD / "broken.png", cycles=8_000_000, autostart=bprg)
for nme in ("panel", "broken"):
    to_print(BUILD / f"{nme}.png", BUILD / f"fig_{nme}.png", scale=3)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
