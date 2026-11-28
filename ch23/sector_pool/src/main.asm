!cpu 6510
!to "build/sector_pool.prg", cbm
; SECTOR POOL
; Fixed-capacity pool and uniform-grid broad phase for Chapter 23.
* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00
* = $0810
SCREEN       = $0400
COLOR_RAM    = $d800
!ifdef TEST {
JOY2         = test_joy
} else {
JOY2         = $dc00
}
VIC_BORDER   = $d020
VIC_BG       = $d021
RASTER       = $d012
STOP_SCAN    = $ffe1
ZP_LO        = $fb
ZP_HI        = $fc
LEFT         = 4
RIGHT        = 8
FIRE         = 16
FRAME_LINE   = 250
CAPACITY     = 24
GRID_COLS    = 5
GRID_ROWS    = 5
CELL_COUNT   = 25
CELL_NONE    = $ff
start:
    jsr acquire_host
    jsr configure
    jsr draw_layout
main_loop:
    jsr wait_frame
!ifdef TEST {
    jsr test_feed
}
    jsr render_objects      ; first: draw last frame's world while the beam is in the border
!ifdef TEST {
render_done:
}
    jsr snapshot_input
    jsr apply_controls
    jsr update_active
    jsr rebuild_grid
    jsr scan_pairs
    jsr publish_hud
    jsr STOP_SCAN
    bne main_loop
release:
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_zp_lo
    sta ZP_LO
    lda old_zp_hi
    sta ZP_HI
    rts
acquire_host:
    lda VIC_BORDER
    sta old_border
    lda VIC_BG
    sta old_background
    lda ZP_LO
    sta old_zp_lo
    lda ZP_HI
    sta old_zp_hi
    rts
configure:
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    sta joy_now
    sta joy_previous
    sta joy_edges
    sta dense_mode
    sta pair_count_lo
    sta pair_count_hi
    sta hit_count
    sta rejected_spawns
    sta spawn_seed
    sta frame_counter
    jsr clear_pool
@seed:
    jsr spawn_object
    lda active_count
    cmp #8
    bne @seed
    rts
clear_pool:
    ldx #CAPACITY-1
@loop:
    lda #0
    sta object_active,x
    sta object_x,x
    sta object_y,x
    sta object_dx,x
    lda #CELL_NONE
    sta object_next,x
    dex
    bpl @loop
    lda #0
    sta active_count
    rts
wait_frame:
@leave:
    lda RASTER
    cmp #FRAME_LINE
    beq @leave
@reach:
    lda RASTER
    cmp #FRAME_LINE
    bne @reach
    inc frame_counter
    rts
snapshot_input:
    lda JOY2
    eor #$ff
    and #$1f
    sta joy_now
    lda joy_previous
    eor #$ff
    and joy_now
    sta joy_edges
    lda joy_now
    sta joy_previous
    rts
apply_controls:
    lda joy_edges
    and #FIRE
    beq @remove
    jsr spawn_object
@remove:
    lda joy_edges
    and #LEFT
    beq @mode
    jsr remove_last
@mode:
    lda joy_edges
    and #RIGHT
    beq @done
    lda dense_mode
    eor #1
    sta dense_mode
@done:
    rts
spawn_object:
    jsr allocate_slot
    bcs @full
    lda #1
    sta object_active,x
    inc active_count
    lda spawn_seed
    and #$07
    clc
    adc #1
    sta object_x,x
    lda dense_mode
    bne @dense_x
    lda spawn_seed
    asl
    clc
    adc #3
    and #$1f
    clc
    adc #4
    sta object_x,x
@dense_x:
    lda spawn_seed
    lsr
    and #$0f
    clc
    adc #5
    sta object_y,x
    txa
    and #1
    beq @right
    lda #$ff
    bne @store_dx
@right:
    lda #1
@store_dx:
    sta object_dx,x
    inc spawn_seed
    clc
    rts
@full:
    inc rejected_spawns
    sec
    rts
allocate_slot:
    ldx #0
@loop:
    lda object_active,x
    beq @found
    inx
    cpx #CAPACITY
    bne @loop
    sec
    rts
@found:
    clc
    rts
remove_last:
    ldx #CAPACITY-1
@loop:
    lda object_active,x
    bne @remove
    dex
    bpl @loop
    rts
@remove:
    lda #0
    sta object_active,x
    dec active_count
    rts
update_active:
    ldx #0
@loop:
    lda object_active,x
    beq @next
    lda object_x,x
    clc
    adc object_dx,x
    sta object_x,x
    cmp #1
    bcc @reflect
    cmp #39
    bcc @next
@reflect:
    lda object_dx,x
    eor #$ff
    clc
    adc #1
    sta object_dx,x
    lda object_x,x
    clc
    adc object_dx,x
    sta object_x,x
@next:
    inx
    cpx #CAPACITY
    bne @loop
    rts
rebuild_grid:
    ldx #CELL_COUNT-1
    lda #CELL_NONE
@clear:
    sta cell_head,x
    dex
    bpl @clear
    ldx #0
@insert:
    lda object_active,x
    beq @next
    jsr compute_cell
    tay
    lda cell_head,y
    sta object_next,x
    txa
    sta cell_head,y
@next:
    inx
    cpx #CAPACITY
    bne @insert
    rts
compute_cell:
    lda object_x,x
    lsr
    lsr
    lsr
    sta cell_col
    lda object_y,x
    lsr
    lsr
    lsr
    tay
    lda row_cell_base,y
    clc
    adc cell_col
    rts
scan_pairs:
    lda #0
    sta pair_count_lo
    sta pair_count_hi
    sta hit_count
    ldx #0
@cell:
    stx cell_index
    lda cell_head,x
    cmp #CELL_NONE
    beq @next_cell
    sta object_a
@outer:
    ldy object_a
    lda object_next,y
    cmp #CELL_NONE
    beq @next_cell
    sta object_b
@inner:
    jsr count_pair
    jsr test_pair
    ldy object_b
    lda object_next,y
    cmp #CELL_NONE
    beq @advance_outer
    sta object_b
    jmp @inner
@advance_outer:
    ldy object_a
    lda object_next,y
    sta object_a
    jmp @outer
@next_cell:
    ldx cell_index
    inx
    cpx #CELL_COUNT
    bne @cell
    rts
count_pair:
    inc pair_count_lo
    bne @done
    inc pair_count_hi
@done:
    rts
test_pair:
    ldx object_a
    ldy object_b
    lda object_x,x
    cmp object_x,y
    bne @done
    lda object_y,x
    cmp object_y,y
    bne @done
    inc hit_count
@done:
    rts
render_objects:
    lda #$20
    ldx #0
@clear:
    sta SCREEN+160,x
    sta SCREEN+416,x
    sta SCREEN+672,x
    inx
    bne @clear
    ldx #31
@tail:
    sta SCREEN+928,x
    dex
    bpl @tail
    ldx #0
@draw:
    lda object_active,x
    beq @next
    stx draw_index
    ldy object_y,x
    lda row_lo,y
    sta ZP_LO
    lda row_hi,y
    sta ZP_HI
    ldy object_x,x
    lda #$51
    sta (ZP_LO),y
    ldx draw_index
@next:
    inx
    cpx #CAPACITY
    bne @draw
    rts
draw_layout:
    lda #$20
    ldx #0
@clear:
    sta SCREEN,x
    sta SCREEN+256,x
    sta SCREEN+512,x
    sta SCREEN+768,x
    lda #11
    sta COLOR_RAM,x
    sta COLOR_RAM+256,x
    sta COLOR_RAM+512,x
    sta COLOR_RAM+768,x
    lda #$20
    inx
    bne @clear
    ldx #39
@text:
    lda title_text,x
    sta SCREEN,x
    lda status_text,x
    sta SCREEN+40,x
    lda control_text,x
    sta SCREEN+80,x
    lda #1
    sta COLOR_RAM,x
    sta COLOR_RAM+40,x
    sta COLOR_RAM+80,x
    dex
    bpl @text
    rts
publish_hud:
    lda active_count
    ldx #42
    jsr write_hex
    lda pair_count_hi
    ldx #51
    jsr write_hex
    lda pair_count_lo
    ldx #53
    jsr write_hex
    lda hit_count
    ldx #60
    jsr write_hex
    lda rejected_spawns
    ldx #70
    jsr write_hex
    lda dense_mode
    ora #$30
    sta SCREEN+79
    rts
write_hex:
    pha
    and #$0f
    tay
    lda hex_digits,y
    sta SCREEN+1,x
    pla
    lsr
    lsr
    lsr
    lsr
    tay
    lda hex_digits,y
    sta SCREEN,x
    rts
title_text:   !scr "sector pool / fixed pool + 5x5 grid     "
status_text:  !scr "n:08 pairs:0000 hit:00 reject:00 dense:0"
control_text: !scr "fire add  left remove  right dense      "
hex_digits:   !scr "0123456789abcdef"
!ifdef TEST {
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
script:
    !byte 20, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 60, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 1, $fb
    !byte 1, $ff
    !byte 20, $ff
    !byte 1, $f7
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 80, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 1, $ef
    !byte 1, $ff
    !byte 80, $ff
script_end:
}
test_joy:   !byte $ff
row_cell_base:
    !byte 0,5,10,15,20
row_lo:
    !for row,0,24 {!byte <(SCREEN+row*40)}
row_hi:
    !for row,0,24 {!byte >(SCREEN+row*40)}
object_active: !fill CAPACITY,0
object_x:      !fill CAPACITY,0
object_y:      !fill CAPACITY,0
object_dx:     !fill CAPACITY,0
object_next:   !fill CAPACITY,CELL_NONE
cell_head:     !fill CELL_COUNT,CELL_NONE
active_count:    !byte 0
pair_count_lo:   !byte 0
pair_count_hi:   !byte 0
hit_count:       !byte 0
rejected_spawns: !byte 0
dense_mode:      !byte 0
spawn_seed:      !byte 0
frame_counter:   !byte 0
joy_now:         !byte 0
joy_previous:    !byte 0
joy_edges:       !byte 0
cell_col:        !byte 0
cell_index:      !byte 0
object_a:        !byte 0
object_b:        !byte 0
draw_index:      !byte 0
old_border:      !byte 0
old_background:  !byte 0
old_zp_lo:       !byte 0
old_zp_hi:       !byte 0
