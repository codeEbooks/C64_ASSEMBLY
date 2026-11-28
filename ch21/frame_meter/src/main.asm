!cpu 6510
!to "build/frame_meter.prg", cbm

; FRAME METER
; Compact profiling lab for Chapter 21.

* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00

* = $0810

SCREEN          = $0400
COLOR_RAM       = $d800
!ifdef TEST {
JOY2            = test_joy
} else {
JOY2            = $dc00
}
VIC_D018        = $d018
VIC_BORDER      = $d020
VIC_BG          = $d021
RASTER          = $d012
STOP_SCAN       = $ffe1

DIR_UP          = 1
DIR_DOWN        = 2
BUTTON_FIRE     = 16
PHASE_INPUT     = 0
PHASE_LOGIC     = 1
PHASE_COLLISION = 2
PHASE_RENDER    = 3
MIN_ENTITIES    = 4
MAX_ENTITIES    = 12
FRAME_START     = 250
FRAME_BUDGET    = 50*63          ; cycles: 50 PAL raster lines
CIA2_TALO       = $dd04
CIA2_TAHI       = $dd05
CIA2_ICR        = $dd0d
CIA2_CRA        = $dd0e

ZP_SCREEN_LO    = $fb
ZP_SCREEN_HI    = $fc

start:
    jsr acquire_host
    jsr configure_machine
    jsr draw_layout

main_loop:
    jsr wait_frame
!ifdef TEST {
    jsr test_feed
}
    jsr read_timer
    sta frame_start_lo
    stx frame_start_hi

    ldx #PHASE_INPUT
    lda #5
    jsr begin_phase
!ifdef TEST {
probe_body_1:
}
    jsr snapshot_input
    jsr update_load
!ifdef TEST {
probe_end_1:
}
    jsr end_phase

    ldx #PHASE_LOGIC
    lda #3
    jsr begin_phase
!ifdef TEST {
probe_body_2:
}
    jsr update_entities
!ifdef TEST {
probe_end_2:
}
    jsr end_phase

    ldx #PHASE_COLLISION
    lda #2
    jsr begin_phase
!ifdef TEST {
probe_body_3:
}
    jsr scan_collisions
    lda stress_mode
    beq @one_scan
    jsr scan_collisions
@one_scan:
!ifdef TEST {
probe_end_3:
}
    jsr end_phase

    ldx #PHASE_RENDER
    lda #6
    jsr begin_phase
!ifdef TEST {
probe_body_4:
}
    jsr render_world
!ifdef TEST {
probe_end_4:
}
    jsr end_phase

    jsr finish_frame
    jsr publish_hud
    jsr STOP_SCAN
    bne main_loop

release:
    lda #0
    sta CIA2_CRA            ; stop the timer
    lda old_d018
    sta VIC_D018
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_zp_fb
    sta ZP_SCREEN_LO
    lda old_zp_fc
    sta ZP_SCREEN_HI
    rts

acquire_host:
    lda VIC_D018
    sta old_d018
    lda VIC_BORDER
    sta old_border
    lda VIC_BG
    sta old_background
    lda ZP_SCREEN_LO
    sta old_zp_fb
    lda ZP_SCREEN_HI
    sta old_zp_fc
    rts

configure_machine:
    lda #$14
    sta VIC_D018
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    sta joy_now
    sta joy_previous
    sta joy_edges
    sta stress_mode
    sta max_frame_lo
    sta max_frame_hi
    lda #MIN_ENTITIES
    sta entity_count
    lda #$7f
    sta CIA2_ICR            ; no NMI from CIA 2
    lda #$ff
    sta CIA2_TALO
    sta CIA2_TAHI
    lda #%00010001          ; load the latch, start, continuous: one count per cycle
    sta CIA2_CRA
; calibrate: an empty phase measures only the cost of measuring
    sei
    lda #0
    sta overhead
    ldx #PHASE_INPUT
    jsr begin_phase         ; nothing in between
    jsr end_phase           ; ... so this is pure overhead
    lda phase_lo+PHASE_INPUT
    sta overhead
    cli
    lda #0
    ldx #3
@clear:
    sta phase_lo,x
    sta phase_hi,x
    sta phase_max_lo,x
    sta phase_max_hi,x
    dex
    bpl @clear
    rts

wait_frame:
@leave:
    lda RASTER
    cmp #FRAME_START
    beq @leave
@reach:
    lda RASTER
    cmp #FRAME_START
    bne @reach
    rts

read_timer:                 ; A = low, X = high byte of CIA 2 timer A (counting down)
@again:
    ldx CIA2_TAHI
    lda CIA2_TALO
    cpx CIA2_TAHI           ; the high byte changed meanwhile: read again
    bne @again
    rts

begin_phase:
    stx phase_index
    sta VIC_BORDER
    jsr read_timer
    sta phase_start_lo
    stx phase_start_hi
    rts

end_phase:
    jsr read_timer
    sta now_lo
    stx now_hi
    lda phase_start_lo      ; elapsed = start - now (the timer counts down) - overhead
    sec
    sbc now_lo
    sta elapsed_lo
    lda phase_start_hi
    sbc now_hi
    sta elapsed_hi
    lda elapsed_lo
    sec
    sbc overhead
    sta elapsed_lo
    lda elapsed_hi
    sbc #0
    sta elapsed_hi
    tay
    ldx phase_index
    lda elapsed_lo
phase_measured:             ; A = low, Y = high, X = phase
    sta phase_lo,x
    tya
    sta phase_hi,x
    cmp phase_max_hi,x      ; keep the largest value, high byte first
    bcc @done
    bne @new
    lda elapsed_lo
    cmp phase_max_lo,x
    bcc @done
@new:
    lda elapsed_lo
    sta phase_max_lo,x
    lda elapsed_hi
    sta phase_max_hi,x
@done:
    lda #0
    sta VIC_BORDER
    rts

finish_frame:
    jsr read_timer
    sta now_lo
    stx now_hi
    lda frame_start_lo
    sec
    sbc now_lo
    sta frame_lo
    lda frame_start_hi
    sbc now_hi
    sta frame_hi
    tay
    lda frame_lo
frame_measured:             ; A = low, Y = high
    cpy max_frame_hi
    bcc @budget
    bne @new
    cmp max_frame_lo
    bcc @budget
@new:
    sta max_frame_lo
    sty max_frame_hi
@budget:
    lda #0
    sta budget_over
    lda frame_lo
    cmp #<FRAME_BUDGET
    lda frame_hi
    sbc #>FRAME_BUDGET
    bcc @done
    lda #1
    sta budget_over
@done:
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

update_load:
    lda joy_edges
    and #DIR_UP
    beq @down
    lda entity_count
    cmp #MAX_ENTITIES
    bcs @down
    clc
    adc #4
    sta entity_count
@down:
    lda joy_edges
    and #DIR_DOWN
    beq @fire
    lda entity_count
    cmp #MIN_ENTITIES
    beq @fire
    sec
    sbc #4
    sta entity_count
@fire:
    lda joy_edges
    and #BUTTON_FIRE
    beq @done
    lda stress_mode
    eor #1
    sta stress_mode
@done:
    rts

update_entities:
    ldx #0
@loop:
    lda entity_x,x
    clc
    adc entity_dx,x
    sta entity_x,x
    cmp #1
    bcc @reflect
    cmp #39
    bcc @next
@reflect:
    lda entity_dx,x
    eor #$ff
    clc
    adc #1
    sta entity_dx,x
    lda entity_x,x
    clc
    adc entity_dx,x
    sta entity_x,x
@next:
    inx
    cpx entity_count
    bne @loop
    rts

scan_collisions:
    lda #0
    sta collision_hits
    ldx #0
@outer:
    txa
    tay
    iny
@inner:
    lda entity_x,x
    cmp entity_x,y
    bne @next
    lda entity_y,x
    cmp entity_y,y
    bne @next
    inc collision_hits
@next:
    iny
    cpy entity_count
    bne @inner
    inx
    txa
    clc
    adc #1
    cmp entity_count
    bcc @outer
@done:
    rts

render_world:
    lda #$20
    ldx #0
@clear:
    sta SCREEN+160,x
    sta SCREEN+416,x
    sta SCREEN+672,x
    inx
    bne @clear
    ldx #31
@clear_tail:
    sta SCREEN+928,x
    dex
    bpl @clear_tail
    ldx #0
@draw:
    stx draw_index
    ldy entity_y,x
    lda row_lo,y
    sta ZP_SCREEN_LO
    lda row_hi,y
    sta ZP_SCREEN_HI
    ldy entity_x,x
    lda #$51
    sta (ZP_SCREEN_LO),y
    ldx draw_index
    inx
    cpx entity_count
    bne @draw
    rts

draw_layout:
    lda #$20
    ldx #0
@clear:
    sta SCREEN,x
    sta SCREEN+256,x
    sta SCREEN+512,x
    sta SCREEN+744,x
    lda #11
    sta COLOR_RAM,x
    sta COLOR_RAM+256,x
    sta COLOR_RAM+512,x
    sta COLOR_RAM+744,x
    lda #$20
    inx
    bne @clear
    ldx #39
@hud:
    lda hud_template,x
    sta SCREEN,x
    lda control_text,x
    sta SCREEN+80,x
    lda hud_row1,x
    sta SCREEN+40,x
    lda #1
    sta COLOR_RAM,x
    sta COLOR_RAM+40,x
    sta COLOR_RAM+80,x
    dex
    bpl @hud
    rts

publish_hud:
    lda entity_count
    ldx #2
    jsr write_hex
    lda frame_hi
    ldx #8
    jsr write_hex
    lda frame_lo
    ldx #10
    jsr write_hex
    lda max_frame_hi
    ldx #16
    jsr write_hex
    lda max_frame_lo
    ldx #18
    jsr write_hex
    lda phase_hi+PHASE_INPUT
    ldx #42
    jsr write_hex
    lda phase_lo+PHASE_INPUT
    ldx #44
    jsr write_hex
    lda phase_hi+PHASE_LOGIC
    ldx #49
    jsr write_hex
    lda phase_lo+PHASE_LOGIC
    ldx #51
    jsr write_hex
    lda phase_hi+PHASE_COLLISION
    ldx #56
    jsr write_hex
    lda phase_lo+PHASE_COLLISION
    ldx #58
    jsr write_hex
    lda phase_hi+PHASE_RENDER
    ldx #63
    jsr write_hex
    lda phase_lo+PHASE_RENDER
    ldx #65
    jsr write_hex
    lda overhead
    ldx #72
    jsr write_hex
    ldx #0
    lda budget_over
    beq @status
    ldx #2
@status:
    lda status_text,x
    sta SCREEN+22
    lda status_text+1,x
    sta SCREEN+23
    lda stress_mode
    ora #$30
    sta SCREEN+106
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

hud_template:
    !scr "n:04  f:0000  m:0000  ok  budget:0c4e   "
hud_row1:
    !scr "i:0000 l:0000 c:0000 r:0000 ovh:00      "
control_text:
    !scr "up/down load  fire stress:0  stop exits "
status_text:
    !scr "okov"
hex_digits:
    !scr "0123456789abcdef"

row_lo:
    !byte <(SCREEN+160),<(SCREEN+200),<(SCREEN+240)
    !byte <(SCREEN+280),<(SCREEN+320),<(SCREEN+360)
    !byte <(SCREEN+400),<(SCREEN+440),<(SCREEN+480)
    !byte <(SCREEN+520),<(SCREEN+560),<(SCREEN+600)
    !byte <(SCREEN+640),<(SCREEN+680),<(SCREEN+720)
    !byte <(SCREEN+760),<(SCREEN+800),<(SCREEN+840)
    !byte <(SCREEN+880),<(SCREEN+920)
row_hi:
    !byte >(SCREEN+160),>(SCREEN+200),>(SCREEN+240)
    !byte >(SCREEN+280),>(SCREEN+320),>(SCREEN+360)
    !byte >(SCREEN+400),>(SCREEN+440),>(SCREEN+480)
    !byte >(SCREEN+520),>(SCREEN+560),>(SCREEN+600)
    !byte >(SCREEN+640),>(SCREEN+680),>(SCREEN+720)
    !byte >(SCREEN+760),>(SCREEN+800),>(SCREEN+840)
    !byte >(SCREEN+880),>(SCREEN+920)

entity_x:
    !byte 3,7,11,15,19,23,27,31,35,9,21,33
entity_y:
    !byte 2,4,6,8,10,12,14,16,18,3,9,15
entity_dx:
    !byte 1,$ff,1,$ff,1,$ff,1,$ff,1,$ff,1,$ff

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
    !byte 60, $ff
    !byte 1, $fe
    !byte 60, $ff
    !byte 1, $fe
    !byte 60, $ff
    !byte 1, $ef
    !byte 60, $ff
    !byte 1, $fd
    !byte 60, $ff
    !byte 1, $fd
    !byte 60, $ff
    !byte 1, $ef
    !byte 60, $ff
script_end:
}
test_joy:   !byte $ff
entity_count:      !byte 4
stress_mode:       !byte 0
joy_now:           !byte 0
joy_previous:      !byte 0
joy_edges:         !byte 0
phase_index:       !byte 0
phase_start_lo:    !byte 0
phase_start_hi:    !byte 0
frame_start_lo:    !byte 0
frame_start_hi:    !byte 0
now_lo:            !byte 0
now_hi:            !byte 0
elapsed_lo:        !byte 0
elapsed_hi:        !byte 0
overhead:          !byte 0
phase_lo:          !fill 4,0
phase_hi:          !fill 4,0
phase_max_lo:      !fill 4,0
phase_max_hi:      !fill 4,0
frame_lo:          !byte 0
frame_hi:          !byte 0
max_frame_lo:      !byte 0
max_frame_hi:      !byte 0
budget_over:       !byte 0
collision_hits:    !byte 0
draw_index:        !byte 0

old_d018:          !byte 0
old_border:        !byte 0
old_background:    !byte 0
old_zp_fb:         !byte 0
old_zp_fc:         !byte 0
