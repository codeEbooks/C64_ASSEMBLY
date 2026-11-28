"""Chapter 7: pointer/table/record lab (VICE trace = model), the entity pool, pool pressure,
and the zero-page pointer that wraps at $FF."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import LAB_PRELUDE, STUB, build, labels, run_lab, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch07"
BUILD = ED2 / "build" / "ch07"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}

LAB = '!cpu 6510\n!to "build/lab07.prg", cbm\n' + LAB_PRELUDE + r"""
ptr        = $fb            ; a zero-page pointer pair
ENT_X      = 0              ; record layout, 6 bytes
ENT_Y      = 1
ENT_DX     = 2
ENT_DY     = 3
ENT_GLYPH  = 4
ENT_FLAGS  = 5
ENTITY_SIZE = 6

lab:
    cld
; ---- 7.2 build a pointer, 7.5 advance it by one across a page ------
ex_ptr:
    lda #<message
    sta ptr
    lda #>message
    sta ptr+1
    lda #$ff                ; now pretend it points at $12FF
    sta ptr
    lda #$12
    sta ptr+1
    inc ptr                 ; $FF -> $00, Z=1
    bne +
    inc ptr+1               ; $12 -> $13: $1300, not $1200
+
; ---- 7.5 advance by a stride of 6 --------------------------------
ex_stride:
    lda #$fe
    sta ptr
    lda #$20
    sta ptr+1               ; $20FE
    clc
    lda ptr
    adc #ENTITY_SIZE
    sta ptr                 ; $04, C=1
    lda ptr+1
    adc #0                  ; carry into the high byte: $2104
    sta ptr+1
; ---- 7.7 a table replaces a branch ladder -----------------------
ex_table:
    ldx #3                  ; direction 3 = left
    lda dx_table,x
    sta player_dx           ; $FF = -1
    lda dy_table,x
    sta player_dy
; ---- 7.8 structure of arrays: move every active entity ----------
ex_soa:
    ldx #3
-   lda soa_flags,x
    beq +                   ; inactive: skip
    lda soa_x,x
    clc
    adc soa_dx,x
    sta soa_x,x
+   dex
    bpl -
; ---- 7.10 index times eight, 7.11 an offset table ----------------
ex_index:
    ldx #5
    txa
    asl
    asl
    asl                     ; 5 * 8 = 40
    tay
    ldx #5
    ldy entity_offset,x     ; 5 * 6 = 30, from the table
; ---- 7.13 one pointer selects one record ------------------------
ex_record:
    lda #<records+ENTITY_SIZE
    sta ptr
    lda #>records+ENTITY_SIZE
    sta ptr+1               ; second record
    ldy #ENT_X
    lda (ptr),y
    ldy #ENT_GLYPH
    lda (ptr),y
    ldy #ENT_FLAGS
    lda (ptr),y
; ---- 7.21 a pointer pair that starts at $FF -----------------------
ex_wrap:
    lda #$2f
    sta $00                 ; the value the KERNAL already put there
    lda #$11
    sta $c240               ; the byte we mean to read
    lda #$99
    sta $2f40               ; the byte we will actually read
    lda #$40
    sta $ff                 ; pointer low byte at $FF ...
    lda #$c2
    sta $0100               ; ... high byte meant to be at $0100
    ldy #0
    lda ($ff),y             ; reads the high byte from $00, not $0100
lab_end:
    rts

message:       !scr "ready"
dx_table:      !byte 0, 1, 0, $ff, 0
dy_table:      !byte 0, 0, 1, 0, $ff
player_dx:     !byte 0
player_dy:     !byte 0
soa_x:         !byte 10, 20, 30, 40
soa_dx:        !byte 1, $ff, 2, 3
soa_flags:     !byte 1, 1, 0, 1
entity_offset: !byte 0, 6, 12, 18, 24, 30, 36, 42
records:       !byte 10, 12, 1, 0, $51, 1   ; x y dx dy glyph flags
               !byte 30, 12, $ff, 0, $57, 1
"""
write_project(REPO / "lab", {"src/main.asm": LAB})
lab, n, L, cpu = run_lab(REPO / "lab", BUILD)
facts["lab_instructions"] = n
m = cpu.m
facts["soa_x_after"] = [m[L["soa_x"] + i] for i in range(4)]
facts["wrap_read"] = f"${cpu.a:02X}"

# ================================================================ entity pool
POOL = """\
!cpu 6510
!to "build/entity_pool.prg", cbm

""" + STUB + """
SCREEN_ROW   = $05e0        ; row 12
COLOR_ROW    = $d9e0
CHROUT       = $ffd2
STOP         = $ffe1
entity_ptr   = $fb

ENT_X        = 0            ; record layout
ENT_OLD_X    = 1
ENT_DX       = 2
ENT_GLYPH    = 3
ENT_COLOR    = 4
ENT_FLAGS    = 5
ENTITY_SIZE  = 6
MAX_ENTITIES = 8
FLAG_ACTIVE  = 1
FRAMES       = 160

start:
    lda #$93
    jsr CHROUT              ; clear the screen
    jsr reset_pool
    lda #4                  ; x
    ldx #1                  ; dx
    ldy #$51                ; glyph: ball
    jsr set_spawn_params
    lda #1                  ; white
    sta spawn_color
    jsr spawn_entity
    lda #14
    ldx #2
    ldy #$57                ; glyph: circle
    jsr set_spawn_params
    lda #7                  ; yellow
    sta spawn_color
    jsr spawn_entity
    lda #25
    ldx #3
    ldy #$58                ; glyph: club
    jsr set_spawn_params
    lda #13                 ; light green
    sta spawn_color
    jsr spawn_entity

    lda #FRAMES
    sta ticks_left
frame:
    jsr wait_frame
    jsr update_and_draw
    jsr STOP
    beq done
    dec ticks_left
    bne frame
done:
    rts

set_spawn_params:
    sta spawn_x
    stx spawn_dx
    sty spawn_glyph
    rts

point_first:
    lda #<entities
    sta entity_ptr
    lda #>entities
    sta entity_ptr+1
    rts

reset_pool:
    jsr point_first
    lda #0
    ldy #MAX_ENTITIES*ENTITY_SIZE-1
clear:
    sta (entity_ptr),y
    dey
    bpl clear
    rts

; out: C=1 and the record filled, or C=0 when every slot is active
spawn_entity:
    jsr point_first
    lda #MAX_ENTITIES
    sta entity_left
find:
    ldy #ENT_FLAGS
    lda (entity_ptr),y
    and #FLAG_ACTIVE
    beq store
    jsr next_entity
    dec entity_left
    bne find
    clc                     ; no free record
    rts
store:
    ldy #ENT_X
    lda spawn_x
    sta (entity_ptr),y
    iny
    sta (entity_ptr),y      ; old X starts equal
    iny
    lda spawn_dx
    sta (entity_ptr),y
    iny
    lda spawn_glyph
    sta (entity_ptr),y
    iny
    lda spawn_color
    sta (entity_ptr),y
    iny
    lda #FLAG_ACTIVE
    sta (entity_ptr),y      ; publish last
    sec
    rts

update_and_draw:
    lda #32
    ldy #39
clear_row:
    sta SCREEN_ROW,y
    dey
    bpl clear_row
    jsr point_first
    lda #MAX_ENTITIES
    sta entity_left
entity:
    ldy #ENT_FLAGS
    lda (entity_ptr),y
    and #FLAG_ACTIVE
    beq advance
    ldy #ENT_X
    lda (entity_ptr),y      ; A = current X
    ldy #ENT_OLD_X
    sta (entity_ptr),y      ; keep it as old X
    ldy #ENT_DX
    clc
    adc (entity_ptr),y      ; A = X + DX
    cmp #40
    bcc store_x
    sbc #40                 ; wrap around the row
store_x:
    ldy #ENT_X
    sta (entity_ptr),y
    sta draw_x
    ldy #ENT_GLYPH
    lda (entity_ptr),y
    ldy draw_x
    sta SCREEN_ROW,y
    ldy #ENT_COLOR
    lda (entity_ptr),y
    ldy draw_x
    sta COLOR_ROW,y
advance:
    jsr next_entity
    dec entity_left
    bne entity
    rts

next_entity:
    clc
    lda entity_ptr
    adc #ENTITY_SIZE
    sta entity_ptr
    lda entity_ptr+1
    adc #0
    sta entity_ptr+1
    rts

wait_frame:                 ; wait for raster line 0, then leave it
-   lda $d011
    bmi -
    lda $d012
    bne -
-   lda $d012
    beq -
    rts

spawn_x:     !byte 0
spawn_dx:    !byte 0
spawn_glyph: !byte 0
spawn_color: !byte 0
entity_left: !byte 0
ticks_left:  !byte 0
draw_x:      !byte 0
entities:
    !fill MAX_ENTITIES*ENTITY_SIZE, 0
"""
write_project(REPO / "entity_pool", {"src/main.asm": POOL})
rc, msg, prg, vs = build(REPO / "entity_pool")
assert rc == 0, msg
PL = labels(vs)
# three frames of the motion: after 10, 20 and 30 passes of the frame loop
mon = BUILD / "mon_pool.txt"
mon.write_text(f'trace exec {PL["frame"]:04x}\n', encoding="ascii")
run_vice(None, cycles=8_000_000, autostart=prg, moncommands=mon, monlog=BUILD / "mon_pool.log")
plog = (BUILD / "mon_pool.log").read_text(encoding="latin-1")
stamps = [int(x) for x in re.findall(r"Trace  exec [0-9a-f]{4}\).*\n\.C:[0-9a-f]{4} .* (\d+)\s*$", plog, re.M)]
facts["frame_hits"] = len(stamps)
for k in (10, 40):
    run_vice(BUILD / f"pool_{k}.png", cycles=stamps[k] + 100, autostart=prg)
side_by_side([BUILD / "pool_10.png", BUILD / "pool_40.png"], BUILD / "fig_pool.png", scale=2)
facts["pool_size"] = prg.stat().st_size
# entity record bytes after the program has finished
mon2 = BUILD / "mon_rec.txt"
mon2.write_text(f'trace exec {PL["done"]:04x}\ncommand 1 "m {PL["entities"]:04x} {PL["entities"] + 17:04x}"\n',
                encoding="ascii")
run_vice(None, cycles=12_000_000, autostart=prg, moncommands=mon2, monlog=BUILD / "mon_rec.log")
rlog = (BUILD / "mon_rec.log").read_text(encoding="latin-1").replace(chr(13), "")
i0 = rlog.index("Trace  exec")
recs = [int(x, 16) for chunk in re.findall(r"^>C:[0-9a-f]{4}((?:  ?[0-9a-f]{2})+)", rlog[i0:], re.M)
        for x in chunk.split()[:4]][:18]
facts["records_after"] = [recs[i:i + 6] for i in (0, 6, 12)]

# pool pressure: nine spawns into eight slots
PRESS = POOL.replace("entity_pool.prg", "pressure.prg").replace("""    lda #FRAMES
    sta ticks_left""", """    ldx #6                  ; six more spawns: nine in total
more:
    txa
    pha
    lda #0
    ldx #1
    ldy #$2a
    jsr set_spawn_params
    jsr spawn_entity
    rol results             ; collect C, one bit per spawn
    pla
    tax
    dex
    bne more
    lda #FRAMES
    sta ticks_left""").replace("draw_x:      !byte 0", "draw_x:      !byte 0\nresults:     !byte 0")
write_project(REPO / "pool_pressure", {"src/main.asm": PRESS})
rc, msg, pprg, pvs = build(REPO / "pool_pressure")
assert rc == 0, msg
QL = labels(pvs)
mon3 = BUILD / "mon_press.txt"
mon3.write_text(f'trace exec {QL["frame"]:04x}\ncommand 1 "m {QL["results"]:04x} {QL["results"]:04x}"\n',
                encoding="ascii")
run_vice(None, cycles=4_000_000, autostart=pprg, moncommands=mon3, monlog=BUILD / "mon_press.log")
qlog = (BUILD / "mon_press.log").read_text(encoding="latin-1")
res = int(re.search(rf">C:{QL['results']:04x}  ([0-9a-f]{{2}})", qlog).group(1), 16)
facts["pressure_results"] = f"%{res & 0x3f:06b}"            # six spawns, oldest in bit 5
assert res & 0x3f == 0b111110, facts["pressure_results"]
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
