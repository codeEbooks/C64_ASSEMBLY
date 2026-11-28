!cpu 6510
!to "build/subpixel_pilot.prg", cbm
; SUBPIXEL PILOT
; Compact 8.8 fixed-point and lookup-table lab for Chapter 22.
* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00
* = $0810
SCREEN      = $0400
COLOR_RAM   = $d800
!ifdef TEST {
JOY2        = test_joy
} else {
JOY2        = $dc00
}
VIC_BORDER  = $d020
VIC_BG      = $d021
RASTER      = $d012
STOP_SCAN   = $ffe1
ZP_LO       = $fb
ZP_HI       = $fc
UP          = 1
DOWN        = 2
LEFT        = 4
RIGHT       = 8
FIRE        = 16
FRAME_LINE  = 250
start:
    jsr acquire_host
    jsr configure
    jsr draw_layout
    jsr draw_pilot
main_loop:
    jsr wait_frame
!ifdef TEST {
    jsr test_feed
}
    jsr snapshot_input
    jsr apply_controls
    jsr erase_pilot
    jsr integrate_position
    jsr wrap_position
    jsr draw_pilot
    jsr publish_state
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
    sta heading
    sta fast_mode
    sta moving
    sta x_lo
    sta y_lo
    sta vx_lo
    sta vx_hi
    sta vy_lo
    sta vy_hi
    lda #20
    sta x_hi
    sta old_x
    lda #12
    sta y_hi
    sta old_y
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
    and #LEFT
    beq @right
    dec heading
    lda heading
    and #$0f
    sta heading
    jsr reload_if_moving
@right:
    lda joy_edges
    and #RIGHT
    beq @launch
    inc heading
    lda heading
    and #$0f
    sta heading
    jsr reload_if_moving
@launch:
    lda joy_edges
    and #UP
    beq @stop
    lda #1
    sta moving
    jsr load_velocity
@stop:
    lda joy_edges
    and #DOWN
    beq @speed
    lda #0
    sta moving
    sta vx_lo
    sta vx_hi
    sta vy_lo
    sta vy_hi
@speed:
    lda joy_edges
    and #FIRE
    beq @done
    lda fast_mode
    eor #1
    sta fast_mode
    jsr reload_if_moving
@done:
    rts
reload_if_moving:
    lda moving
    beq @done
    jsr load_velocity
@done:
    rts
load_velocity:
    ldx heading
    lda vx_lo_table,x
    sta vx_lo
    lda vx_hi_table,x
    sta vx_hi
    lda vy_lo_table,x
    sta vy_lo
    lda vy_hi_table,x
    sta vy_hi
    lda fast_mode
    beq @done
    asl vx_lo
    rol vx_hi
    asl vy_lo
    rol vy_hi
@done:
    rts
integrate_position:
    clc
    lda x_lo
    adc vx_lo
    sta x_lo
    lda x_hi
    adc vx_hi
    sta x_hi
    clc
    lda y_lo
    adc vy_lo
    sta y_lo
    lda y_hi
    adc vy_hi
    sta y_hi
    rts
wrap_position:
    lda x_hi
    bmi @x_under
    cmp #40
    bcc @y_check
    sec
    sbc #40
    sta x_hi
    jmp @y_check
@x_under:
    clc
    adc #40
    sta x_hi
@y_check:
    lda y_hi
    bmi @y_under
    cmp #4
    bcc @y_under
    cmp #24
    bcc @done
    sec
    sbc #20
    sta y_hi
    rts
@y_under:
    clc
    adc #20
    sta y_hi
@done:
    rts
erase_pilot:
    ldx old_y
    jsr set_row_pointer
    ldy old_x
    lda #$20
    sta (ZP_LO),y
    rts
draw_pilot:
    ldx y_hi
    jsr set_row_pointer
    ldy x_hi
    lda #$51
    sta (ZP_LO),y
    lda x_hi
    sta old_x
    lda y_hi
    sta old_y
    rts
set_row_pointer:
    lda row_lo,x
    sta ZP_LO
    lda row_hi,x
    sta ZP_HI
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
    lda vector_text,x
    sta SCREEN+80,x
    lda control_text,x
    sta SCREEN+120,x
    lda #1
    sta COLOR_RAM,x
    sta COLOR_RAM+40,x
    sta COLOR_RAM+80,x
    sta COLOR_RAM+120,x
    dex
    bpl @text
    rts
publish_state:
    lda x_hi
    ldx #42
    jsr write_hex
    lda x_lo
    ldx #45
    jsr write_hex
    lda y_hi
    ldx #50
    jsr write_hex
    lda y_lo
    ldx #53
    jsr write_hex
    lda heading
    ldx #58
    jsr write_hex
    lda fast_mode
    clc
    adc #$31
    sta SCREEN+67
    lda vx_hi
    ldx #83
    jsr write_hex
    lda vx_lo
    ldx #85
    jsr write_hex
    lda vy_hi
    ldx #91
    jsr write_hex
    lda vy_lo
    ldx #93
    jsr write_hex
    lda moving
    ora #$30
    sta SCREEN+101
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
title_text:   !scr "subpixel pilot / fixed 8.8 + lut        "
status_text:  !scr "x:14.00 y:0c.00 a:00 speed:1            "
vector_text:  !scr "vx:0000 vy:0000 move:0                  "
control_text: !scr "left/right aim up go down stop fire x2  "
hex_digits:   !scr "0123456789abcdef"
; 16 headings, 22.5 degrees apart, speed 0.5 cell per frame in 8.8 fixed point.
; Computed from the formula when the program is assembled: round(128 * cos(angle)), round(128 * sin(angle)).
; ACME's int() truncates, so the value is shifted into positive numbers (+128.5) before it, and back after.
HEADINGS = 16
PI = 3.14159265358979
vx_lo_table:
    !for k, 0, HEADINGS-1 { !byte <(int(128 * cos(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }
vx_hi_table:
    !for k, 0, HEADINGS-1 { !byte >(int(128 * cos(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }
vy_lo_table:
    !for k, 0, HEADINGS-1 { !byte <(int(128 * sin(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }
vy_hi_table:
    !for k, 0, HEADINGS-1 { !byte >(int(128 * sin(float(k) * 2 * PI / HEADINGS) + 128.5) - 128) }

row_lo:
    !for row,0,24 {!byte <(SCREEN+row*40)}
row_hi:
    !for row,0,24 {!byte >(SCREEN+row*40)}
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
    !byte 10, $ff
    !byte 1, $fe
    !byte 64, $ff
    !byte 1, $f7
    !byte 80, $ff
    !byte 1, $f7
    !byte 1, $ff
    !byte 1, $f7
    !byte 80, $ff
    !byte 1, $ef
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
    !byte 60, $ff
    !byte 1, $fd
    !byte 20, $ff
script_end:
}
test_joy:   !byte $ff
x_lo:          !byte 0
x_hi:          !byte 20
y_lo:          !byte 0
y_hi:          !byte 12
vx_lo:         !byte 0
vx_hi:         !byte 0
vy_lo:         !byte 0
vy_hi:         !byte 0
heading:       !byte 0
fast_mode:     !byte 0
moving:        !byte 0
joy_now:       !byte 0
joy_previous:  !byte 0
joy_edges:     !byte 0
old_x:         !byte 20
old_y:         !byte 12
old_border:    !byte 0
old_background: !byte 0
old_zp_lo:     !byte 0
old_zp_hi:     !byte 0
