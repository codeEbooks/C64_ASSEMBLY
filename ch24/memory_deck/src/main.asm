!cpu 6510
!to "build/memory_deck.prg", cbm
; MEMORY DECK
; Shared data and sprite windows for Chapter 24.
* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00
* = $0810
SCREEN          = $0400
COLOR_RAM       = $d800
SPRITE_POINTERS = SCREEN+$03f8
SPRITE_WINDOW   = $3300
SPRITE_POINTER  = $cc
OVERLAY_WINDOW  = $c100
!ifdef TEST {
JOY2            = test_joy
} else {
JOY2            = $dc00
}
CIA2_PRA        = $dd00
CIA2_DDRA       = $dd02
VIC_SPRITE_X    = $d000
VIC_SPRITE_Y    = $d001
VIC_SPRITE_XMSB = $d010
VIC_SPRITE_ON   = $d015
VIC_BORDER      = $d020
VIC_BG          = $d021
VIC_SPRITE_COLOR = $d027
RASTER          = $d012
STOP_SCAN       = $ffe1
ZP_SRC_LO       = $fb
ZP_SRC_HI       = $fc
ZP_DST_LO       = $fd
ZP_DST_HI       = $fe
LEFT            = 4
RIGHT           = 8
FIRE            = 16
FRAME_LINE      = 250
WINDOW_WIDTH    = 32
WINDOW_ROWS     = 8
!source "src/manifest.asm"  ; written by the build: checksums of the scene pages
entry:
    jsr save_state
    jsr install_display
    lda #0
    sta current_scene
    sta load_count
    sta joy_previous
    jsr load_scene
main_loop:
    jsr wait_frame
!ifdef TEST {
    jsr test_feed
}
    jsr read_controls
    jsr STOP_SCAN
    bne main_loop
    jsr restore_state
    rts
save_state:
    lda ZP_SRC_LO
    sta old_zp_src_lo
    lda ZP_SRC_HI
    sta old_zp_src_hi
    lda ZP_DST_LO
    sta old_zp_dst_lo
    lda ZP_DST_HI
    sta old_zp_dst_hi
    lda VIC_SPRITE_ON
    sta old_sprite_on
    lda VIC_SPRITE_XMSB
    sta old_sprite_xmsb
    lda VIC_SPRITE_X
    sta old_sprite_x
    lda VIC_SPRITE_Y
    sta old_sprite_y
    lda VIC_SPRITE_COLOR
    sta old_sprite_color
    lda SPRITE_POINTERS
    sta old_sprite_pointer
    lda VIC_BORDER
    sta old_border
    lda VIC_BG
    sta old_background
    lda CIA2_PRA
    sta old_cia2_pra
    lda CIA2_DDRA
    sta old_cia2_ddra
    rts
install_display:
    lda CIA2_DDRA
    ora #%00000011
    sta CIA2_DDRA
    lda CIA2_PRA
    ora #%00000011
    sta CIA2_PRA
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    ldx #0
@clear:
    lda #$20
    sta SCREEN,x
    sta SCREEN+$0100,x
    sta SCREEN+$0200,x
    sta SCREEN+$0300,x
    lda #1
    sta COLOR_RAM,x
    sta COLOR_RAM+$0100,x
    sta COLOR_RAM+$0200,x
    sta COLOR_RAM+$0300,x
    inx
    bne @clear
    ldx #39
@labels:
    lda title_text,x
    sta SCREEN,x
    lda control_text,x
    sta SCREEN+40,x
    lda map_text,x
    sta SCREEN+120,x
    dex
    bpl @labels
    lda #SPRITE_POINTER
    sta SPRITE_POINTERS
    lda #160
    sta VIC_SPRITE_X
    lda #190
    sta VIC_SPRITE_Y
    lda #7
    sta VIC_SPRITE_COLOR
    lda VIC_SPRITE_XMSB
    and #%11111110
    sta VIC_SPRITE_XMSB
    lda VIC_SPRITE_ON
    ora #1
    sta VIC_SPRITE_ON
    rts
load_scene:
    lda current_scene
    beq @scene_a
    lda #<scene_b
    sta ZP_SRC_LO
    lda #>scene_b
    sta ZP_SRC_HI
    jmp @copy_page
@scene_a:
    lda #<scene_a
    sta ZP_SRC_LO
    lda #>scene_a
    sta ZP_SRC_HI
@copy_page:
    jsr copy_overlay_page
    jsr copy_sprite_asset
    inc load_count
    jsr render_window
    jsr verify_window
    jsr update_status
    rts
copy_overlay_page:
    ldy #0
@copy:
    lda (ZP_SRC_LO),y
    sta OVERLAY_WINDOW,y
    iny
    bne @copy
    rts
copy_sprite_asset:
    lda current_scene
    beq @sprite_a
    lda #<sprite_b
    sta ZP_SRC_LO
    lda #>sprite_b
    sta ZP_SRC_HI
    jmp @copy
@sprite_a:
    lda #<sprite_a
    sta ZP_SRC_LO
    lda #>sprite_a
    sta ZP_SRC_HI
@copy:
    ldy #0
@byte:
    lda (ZP_SRC_LO),y
    sta SPRITE_WINDOW,y
    iny
    cpy #64
    bne @byte
    rts
render_window:
    lda #<OVERLAY_WINDOW
    sta ZP_SRC_LO
    lda #>OVERLAY_WINDOW
    sta ZP_SRC_HI
    ldx #0
@row:
    lda window_row_lo,x
    sta ZP_DST_LO
    lda window_row_hi,x
    sta ZP_DST_HI
    ldy #0
@column:
    lda (ZP_SRC_LO),y
    sta (ZP_DST_LO),y
    iny
    cpy #WINDOW_WIDTH
    bne @column
    clc
    lda ZP_SRC_LO
    adc #WINDOW_WIDTH
    sta ZP_SRC_LO
    bcc @next_row
    inc ZP_SRC_HI
@next_row:
    inx
    cpx #WINDOW_ROWS
    bne @row
    rts
verify_window:
    lda #0
    ldy #0
@xor:
    eor OVERLAY_WINDOW,y
    iny
    bne @xor
    sta checksum
    ldx current_scene
    cmp expected_xor,x
    beq @ok
    lda #0
    sta verify_ok
    rts
@ok:
    lda #1
    sta verify_ok
    rts
update_status:
    ldx #39
@template:
    lda status_text,x
    sta SCREEN+920,x
    dex
    bpl @template
    lda current_scene
    clc
    adc #1
    sta SCREEN+926
    lda verify_ok
    bne @ok
    lda #5
    sta SCREEN+934
    lda #18
    sta SCREEN+935
    jmp @checksum
@ok:
    lda #15
    sta SCREEN+934
    lda #11
    sta SCREEN+935
@checksum:
    lda checksum
    lsr
    lsr
    lsr
    lsr
    jsr nibble_to_screen
    sta SCREEN+941
    lda checksum
    and #$0f
    jsr nibble_to_screen
    sta SCREEN+942
    lda load_count
    lsr
    lsr
    lsr
    lsr
    jsr nibble_to_screen
    sta SCREEN+950
    lda load_count
    and #$0f
    jsr nibble_to_screen
    sta SCREEN+951
    rts
nibble_to_screen:
    cmp #10
    bcc @digit
    sec
    sbc #9
    rts
@digit:
    clc
    adc #$30
    rts
read_controls:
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
    lda joy_edges
    and #LEFT
    beq @right
    lda #0
    cmp current_scene
    beq @right
    sta current_scene
    jsr load_scene
@right:
    lda joy_edges
    and #RIGHT
    beq @fire
    lda #1
    cmp current_scene
    beq @fire
    sta current_scene
    jsr load_scene
@fire:
!ifdef TEST {
    lda joy_edges
    and #1
    beq +
    inc OVERLAY_WINDOW+77   ; test: another owner writes into the window
+
}
    lda joy_edges
    and #FIRE
    beq @done
    jsr verify_window
    jsr update_status
@done:
    rts
wait_frame:
    lda #FRAME_LINE
@enter:
    cmp RASTER
    bne @enter
@leave:
    cmp RASTER
    beq @leave
    rts
restore_state:
    lda old_sprite_on
    sta VIC_SPRITE_ON
    lda old_sprite_xmsb
    sta VIC_SPRITE_XMSB
    lda old_sprite_x
    sta VIC_SPRITE_X
    lda old_sprite_y
    sta VIC_SPRITE_Y
    lda old_sprite_color
    sta VIC_SPRITE_COLOR
    lda old_sprite_pointer
    sta SPRITE_POINTERS
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_cia2_pra
    sta CIA2_PRA
    lda old_cia2_ddra
    sta CIA2_DDRA
    lda old_zp_src_lo
    sta ZP_SRC_LO
    lda old_zp_src_hi
    sta ZP_SRC_HI
    lda old_zp_dst_lo
    sta ZP_DST_LO
    lda old_zp_dst_hi
    sta ZP_DST_HI
    rts
title_text:
    !scr "memory deck / shared window lab         "
control_text:
    !scr "left:a  right:b  fire:verify  stop:exit "
map_text:
    !scr "assets $3000/$3100 -> window $c100-$c1ff"
status_text:
    !scr "scene:a check:ok sum:00 loads:00        "
window_row_lo:
    !for row,5,12 {!byte <(SCREEN+row*40+4)}
window_row_hi:
    !for row,5,12 {!byte >(SCREEN+row*40+4)}
expected_xor:               ; computed by the build script from the scene pages
    !byte EXPECTED_XOR_A, EXPECTED_XOR_B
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
    !byte 30, $ff
    !byte 1, $ef
    !byte 30, $ff
    !byte 1, $f7
    !byte 30, $ff
    !byte 1, $ef
    !byte 30, $ff
    !byte 1, $fb
    !byte 30, $ff
    !byte 1, $fe
    !byte 30, $ff
    !byte 1, $ef
    !byte 30, $ff
    !byte 30, $ff
script_end:
}
test_joy:   !byte $ff
current_scene: !byte 0
load_count:    !byte 0
checksum:      !byte 0
verify_ok:     !byte 0
joy_now:       !byte 0
joy_previous:  !byte 0
joy_edges:     !byte 0
old_zp_src_lo:      !byte 0
old_zp_src_hi:      !byte 0
old_zp_dst_lo:      !byte 0
old_zp_dst_hi:      !byte 0
old_sprite_on:      !byte 0
old_sprite_xmsb:    !byte 0
old_sprite_x:       !byte 0
old_sprite_y:       !byte 0
old_sprite_color:   !byte 0
old_sprite_pointer: !byte 0
old_border:         !byte 0
old_background:     !byte 0
old_cia2_pra:       !byte 0
old_cia2_ddra:      !byte 0
* = $3000
scene_a:
    !scr "********************************"
    !scr "* memory deck - scene a        *"
    !scr "* static asset at $3000        *"
    !scr "* copied into $c100 window     *"
    !scr "*                              *"
    !scr "*  aaaaaa      aaaaaa          *"
    !scr "*  a    a      a    a          *"
    !scr "********************************"
* = $3100
scene_b:
    !scr "################################"
    !scr "# memory deck - scene b        #"
    !scr "# static asset at $3100        #"
    !scr "# reuses the $c100 window      #"
    !scr "#                              #"
    !scr "#  bbbbbb      bbbbbb          #"
    !scr "#  b    b      b    b          #"
    !scr "################################"
* = $3200
sprite_a:
    !byte %00000000,%00011000,%00000000
    !byte %00000000,%00111100,%00000000
    !byte %00000000,%01111110,%00000000
    !byte %00000000,%11111111,%00000000
    !byte %00000001,%11111111,%10000000
    !byte %00000011,%11111111,%11000000
    !byte %00000111,%11011011,%11100000
    !byte %00001111,%10011001,%11110000
    !byte %00011111,%00011000,%11111000
    !byte %00111110,%00011000,%01111100
    !byte %01111100,%00011000,%00111110
    !byte %11111000,%00011000,%00011111
    !byte %01110000,%00111100,%00001110
    !byte %00100000,%01111110,%00000100
    !byte %00000000,%11111111,%00000000
    !byte %00000001,%11111111,%10000000
    !byte %00000011,%10011001,%11000000
    !byte %00000111,%00011000,%11100000
    !byte %00001110,%00011000,%01110000
    !byte %00000100,%00011000,%00100000
    !byte %00000000,%00011000,%00000000
    !byte 0
* = $3240
sprite_b:
    !byte %00000000,%00011000,%00000000
    !byte %00000000,%00111100,%00000000
    !byte %00000000,%01100110,%00000000
    !byte %00000000,%11000011,%00000000
    !byte %00000001,%10000001,%10000000
    !byte %00000011,%00000000,%11000000
    !byte %00000110,%00000000,%01100000
    !byte %00001100,%00011000,%00110000
    !byte %00011000,%00111100,%00011000
    !byte %00110000,%01111110,%00001100
    !byte %01100000,%11111111,%00000110
    !byte %00110000,%01111110,%00001100
    !byte %00011000,%00111100,%00011000
    !byte %00001100,%00011000,%00110000
    !byte %00000110,%00000000,%01100000
    !byte %00000011,%00000000,%11000000
    !byte %00000001,%10000001,%10000000
    !byte %00000000,%11000011,%00000000
    !byte %00000000,%01100110,%00000000
    !byte %00000000,%00111100,%00000000
    !byte %00000000,%00011000,%00000000
    !byte 0
