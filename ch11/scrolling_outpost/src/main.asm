!cpu 6510
!to "build/outpost.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

SCREEN_A   = $0400
SCREEN_B   = $3400        ; first edition: $0800, on top of the program
COLOR      = $d800
!ifdef TEST {
JOY2       = test_joy
} else {
JOY2       = $dc00
}
CHROUT     = $ffd2
STOP       = $ffe1
IRQ_VECTOR = $0314
KERNAL_IRQ = $ea31
KERNAL_EXIT = $ea81
SPR_DATA   = $3000
SPR_FRAME  = $c0

D018_A = $14
D018_B = $d4               ; screen $3400, characters $1000 (ROM image)
HUD_SCROLL = $00
SPLIT_LINE = 90
FRAME_LINE = 250
PLAY_BASE  = 5*40
PLAY_ROWS  = 16
WORLD_MASK = $3f

zp_dst = $fb
start:
    lda $d000
    sta old_d000
    lda $d001
    sta old_d001
    lda $d010
    sta old_d010
    lda $d015
    sta old_d015
    lda $d017
    sta old_d017
    lda $d01b
    sta old_d01b
    lda $d01c
    sta old_d01c
    lda $d01d
    sta old_d01d
    lda $d027
    sta old_d027
    lda $d011
    sta old_d011
    lda $d012
    sta old_d012
    lda $d016
    sta old_d016
    lda $d018
    sta old_d018
    lda $d01a
    sta old_d01a
    lda $d020
    sta old_border
    lda $d021
    sta old_bg
    lda $dd00
    sta old_bank
    lda $dd02
    sta old_ddra
    lda IRQ_VECTOR
    sta old_irq
    lda IRQ_VECTOR+1
    sta old_irq+1
    lda SCREEN_A+$03f8
    sta old_ptr_a
    lda SCREEN_B+$03f8
    sta old_ptr_b
    sei
    lda $dd02
    ora #%00000011
    sta $dd02
    lda $dd00
    and #%11111100
    ora #%00000011        ; VIC bank 0
    sta $dd00
    lda #$1b              ; display on, 25 rows
    sta $d011
    lda #HUD_SCROLL       ; 38 columns, fine X zero
    sta $d016
    lda #D018_A
    sta $d018
    lda #0
    sta $d020
    sta $d021
    jsr clear_screens
    jsr clear_color
    jsr draw_hud
    jsr build_screen_a
    jsr build_screen_b

    lda #SPR_FRAME
    sta SCREEN_A+$03f8
    sta SCREEN_B+$03f8
    lda #%00000001
    sta $d015
    lda #160
    sta $d000
    lda #126
    sta $d001
    lda $d010
    and #%11111110
    sta $d010
    lda $d017
    and #%11111110
    sta $d017
    lda $d01b
    and #%11111110
    sta $d01b
    lda $d01c
    and #%11111110
    sta $d01c
    lda $d01d
    and #%11111110
    sta $d01d
    lda #7
    sta $d027
    lda #0
    sta active_page
    sta pending_flip
    sta frame_token
    sta split_phase
    sta camera_col
    sta scroll_dir
    lda #7
    sta fine_x
    sta d016_play
    jsr install_irq
    cli

@main:
    jsr wait_tick
    jsr STOP
    bne @run
    jmp quit
@run:
!ifdef TEST {
    ldx tick
    lda script,x
    sta test_joy
    inc tick
}
    jsr read_controls
    jsr step_camera
    jmp @main

wait_tick:
    lda frame_token
@wait:
    cmp frame_token
    beq @wait
    rts

read_controls:
    lda #0
    sta scroll_dir
    lda JOY2
    and #%00000100
    beq @left
    lda JOY2
    and #%00001000
    beq @right
    rts
@left:
    lda #$ff
    sta scroll_dir
    rts
@right:
    lda #1
    sta scroll_dir
    rts
step_camera:
    lda pending_flip
    bne @done
    lda scroll_dir
    beq @done
    bmi @camera_left

@camera_right:
    lda fine_x
    beq @coarse_right
    dec fine_x
    jmp @publish
@coarse_right:
    inc camera_col
    lda camera_col
    and #WORLD_MASK
    sta camera_col
    jsr build_back_page
    lda #7
    sta fine_x
    lda #1
    sta pending_flip
    jmp @publish

@camera_left:
    lda fine_x
    cmp #7
    beq @coarse_left
    inc fine_x
    jmp @publish
@coarse_left:
    lda camera_col
    bne @decrement
    lda #64
    sta camera_col
@decrement:
    dec camera_col
    jsr build_back_page
    lda #0
    sta fine_x
    lda #1
    sta pending_flip
@publish:
    lda fine_x
    and #7
    sta d016_play
@done:
    rts
build_back_page:
    lda active_page
    beq @build_b
    jsr build_screen_a
    lda #D018_A
    sta next_d018
    lda #0
    sta next_page
    rts
@build_b:
    jsr build_screen_b
    lda #D018_B
    sta next_d018
    lda #1
    sta next_page
    rts

build_screen_a:
    lda #<(SCREEN_A+PLAY_BASE)
    sta zp_dst
    lda #>(SCREEN_A+PLAY_BASE)
    sta zp_dst+1
    jsr build_page
    lda #SPR_FRAME
    sta SCREEN_A+$03f8
    rts

build_screen_b:
    lda #<(SCREEN_B+PLAY_BASE)
    sta zp_dst
    lda #>(SCREEN_B+PLAY_BASE)
    sta zp_dst+1
    jsr build_page
    lda #SPR_FRAME
    sta SCREEN_B+$03f8
    rts
build_page:
    lda #0
    sta build_row
@row:
    ldx #0
@column:
    txa
    clc
    adc camera_col
    and #WORLD_MASK
    tay
    lda build_row
    cmp terrain_height,y
    bcc @sky
    lda #$a0             ; reverse space: solid ground
    bne @store
@sky:
    lda #$20
@store:
    sta tile_work
    txa
    tay
    lda tile_work
    sta (zp_dst),y
    inx
    cpx #40
    bne @column

    clc
    lda zp_dst
    adc #40
    sta zp_dst
    bcc @next_row
    inc zp_dst+1
@next_row:
    inc build_row
    lda build_row
    cmp #PLAY_ROWS
    bne @row
    rts
clear_screens:
    lda #$20
    ldx #0
@loop:
    sta SCREEN_A+$000,x
    sta SCREEN_A+$100,x
    sta SCREEN_A+$200,x
    sta SCREEN_A+$300,x
    sta SCREEN_B+$000,x
    sta SCREEN_B+$100,x
    sta SCREEN_B+$200,x
    sta SCREEN_B+$300,x
    dex
    bne @loop
    rts

clear_color:
    lda #5
    ldx #0
@loop:
    sta COLOR+$000,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$300,x
    dex
    bne @loop
    rts

draw_hud:
    ldx #HUD_LEN-1
@copy:
    lda hud_text,x
    sta SCREEN_A+1,x
    sta SCREEN_B+1,x
    dex
    bpl @copy
    rts
install_irq:
    sei
    lda #<raster_irq
    sta IRQ_VECTOR
    lda #>raster_irq
    sta IRQ_VECTOR+1
    lda #0
    sta split_phase
    lda #SPLIT_LINE
    sta $d012
    lda $d011
    and #%01111111       ; compare line below 256
    sta $d011
    lda #1
    sta $d019            ; clear stale raster request
    lda old_d01a
    ora #%00000001
    sta $d01a
    rts

raster_irq:
    lda $d019
    and #%00000001
    beq @other_irq
    lda #1
    sta $d019
    lda split_phase
    bne @frame_boundary

@playfield:
    lda d016_play
    sta $d016
    lda #FRAME_LINE
    sta $d012
    lda #1
    sta split_phase
    jmp KERNAL_EXIT
@frame_boundary:
    lda #HUD_SCROLL
    sta $d016
    lda pending_flip
    beq @no_flip
    lda next_d018
    sta $d018
    lda next_page
    sta active_page
    lda #0
    sta pending_flip
@no_flip:
    inc frame_token
    lda #SPLIT_LINE
    sta $d012
    lda #0
    sta split_phase
    jmp KERNAL_EXIT

@other_irq:
    jmp KERNAL_IRQ
quit:
    sei
    lda old_d01a
    sta $d01a
    lda old_irq
    sta IRQ_VECTOR
    lda old_irq+1
    sta IRQ_VECTOR+1
    lda old_d011
    sta $d011
    lda old_d012
    sta $d012
    lda old_d016
    sta $d016
    lda old_d018
    sta $d018
    lda old_d000
    sta $d000
    lda old_d001
    sta $d001
    lda old_d010
    sta $d010
    lda old_d015
    sta $d015
    lda old_d017
    sta $d017
    lda old_d01b
    sta $d01b
    lda old_d01c
    sta $d01c
    lda old_d01d
    sta $d01d
    lda old_d027
    sta $d027
    lda old_ptr_a
    sta SCREEN_A+$03f8
    lda old_ptr_b
    sta SCREEN_B+$03f8
    lda old_bank
    sta $dd00
    lda old_ddra
    sta $dd02
    lda old_border
    sta $d020
    lda old_bg
    sta $d021
    lda #1
    sta $d019
    cli
    lda #$93
    jsr CHROUT
    rts
tick:     !byte 0
test_joy: !byte $ff
!ifdef TEST {
script:
    !fill 20, $ff           ; idle
    !fill 200, $f7          ; right
    !fill 36, $ff
}
hud_text:
!byte 19,3,18,15,12,12,9,14,7
!byte 32,15,21,20,16,15,19,20   ; 32 = space (the first edition had 0 = @)
hud_end:
HUD_LEN = hud_end-hud_text

terrain_height:
!byte 12,12,11,10,10,9,10,11
!byte 12,13,12,11,10,9,8,9
!byte 10,11,12,12,13,14,13,12
!byte 11,10,9,10,11,12,13,12
!byte 11,10,10,11,12,13,14,15
!byte 14,13,12,11,10,9,10,11
!byte 12,11,10,9,8,8,9,10
!byte 11,12,13,14,13,12,12,11

active_page: !byte 0
next_page:   !byte 0
next_d018:   !byte D018_B
pending_flip: !byte 0
frame_token: !byte 0
split_phase: !byte 0
camera_col:  !byte 0
fine_x:      !byte 7
d016_play:   !byte 7
scroll_dir:  !byte 0
build_row:   !byte 0
tile_work:   !byte 0

old_irq:    !word 0
old_d000:   !byte 0
old_d001:   !byte 0
old_d010:   !byte 0
old_d011:   !byte 0
old_d012:   !byte 0
old_d015:   !byte 0
old_d017:   !byte 0
old_d01b:   !byte 0
old_d01c:   !byte 0
old_d01d:   !byte 0
old_d027:   !byte 0
old_d016:   !byte 0
old_d018:   !byte 0
old_d01a:   !byte 0
old_border: !byte 0
old_bg:     !byte 0
old_bank:   !byte 0
old_ddra:   !byte 0
old_ptr_a:  !byte 0
old_ptr_b:  !byte 0
* = SPR_DATA
player_frame:
!byte %00000000,%00111100,%00000000
!byte %00000000,%01111110,%00000000
!byte %00000001,%11111111,%10000000
!byte %00000111,%11111111,%11100000
!byte %00011111,%11011011,%11111000
!byte %00111111,%10011001,%11111100
!byte %01111111,%11111111,%11111110
!byte %11111111,%11111111,%11111111
!byte %11111111,%10111101,%11111111
!byte %11111111,%11111111,%11111111
!byte %01111111,%11111111,%11111110
!byte %00111111,%11111111,%11111100
!byte %00011111,%01111110,%11111000
!byte %00001110,%00111100,%01110000
!byte %00000110,%00111100,%01100000
!byte %00001100,%01100110,%00110000
!byte %00011000,%11000011,%00011000
!byte %00110001,%10000001,%10001100
!byte %01100011,%00000000,%11000110
!byte %11000000,%00000000,%00000011
!byte %10000000,%00000000,%00000001
!fill 64-(*-player_frame),0
