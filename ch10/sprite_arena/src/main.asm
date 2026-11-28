!cpu 6510
!to "build/sprite_arena.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

SCREEN     = $0400
COLOR      = $d800
!ifdef TEST {
JOY2       = test_joy     ; scripted input, one byte per frame
} else {
JOY2       = $dc00
}
CHROUT     = $ffd2
STOP       = $ffe1
SPR_PTR    = SCREEN+$03f8
SPR_DATA   = $3000
P0_FRAME0  = $c0
P0_FRAME1  = $c1
P1_FRAME0  = $c2
P1_FRAME1  = $c3

WORLD_LEFT   = 0
WORLD_RIGHT  = 220
WORLD_TOP    = 0
WORLD_BOTTOM = 150
X_ORIGIN = 40
Y_ORIGIN = 60
zp_screen = $fb
zp_color  = $fd
start:
    lda $d000
    sta old_d000
    lda $d001
    sta old_d001
    lda $d002
    sta old_d002
    lda $d003
    sta old_d003
    lda $d010
    sta old_d010
    lda $d015
    sta old_d015
    lda $d017
    sta old_d017
    lda $d018
    sta old_d018
    lda $d01b
    sta old_d01b
    lda $d01c
    sta old_d01c
    lda $d01d
    sta old_d01d
    lda $d025
    sta old_d025
    lda $d026
    sta old_d026
    lda $d027
    sta old_d027
    lda $d028
    sta old_d028
    lda SPR_PTR
    sta old_ptr0
    lda SPR_PTR+1
    sta old_ptr1
    lda $dd00
    sta old_bank
    lda $dd02
    sta old_ddra
    lda $d020
    sta old_border
    lda $d021
    sta old_bg

    lda $dd02
    ora #%00000011
    sta $dd02
    lda $dd00
    and #%11111100
    ora #%00000011        ; VIC bank 0
    sta $dd00
    lda #$14              ; screen $0400, ROM chars $1000
    sta $d018

    lda #P0_FRAME0
    sta SPR_PTR
    lda #P1_FRAME0
    sta SPR_PTR+1
    lda #%00000011
    sta $d015             ; enable sprites 0 and 1
    lda #0
    sta $d017             ; no Y expansion
    sta $d01b             ; both above foreground
    sta $d01d             ; no X expansion
    lda #%00000001
    sta $d01c             ; player is multicolor
    lda #6
    sta $d025
    lda #14
    sta $d026
    lda #7
    sta $d027
    lda #2
    sta $d028
    lda #40
    sta player_x
    lda #70
    sta player_y
    lda #180
    sta enemy_x
    lda #70
    sta enemy_y
    lda #$ff
    sta enemy_dx
    lda #0
    sta fire_latch
    sta move_clock
    sta anim_clock
    sta priority_shadow
    sta hw_ss
    sta hw_bg
    sta soft_hit
    lda $d01e            ; clear stale collision latches
    lda $d01f
    lda #$93
    jsr CHROUT
    jsr draw_arena
    jsr animate
    jsr publish_sprites

@frame:
    jsr wait_frame
    jsr STOP
    bne @run
    jmp quit
@run:
!ifdef TEST {
    ldx frame_no
    lda script,x
    sta test_joy
    inc frame_no
}
    lda $d01e
    sta hw_ss             ; one read owns the latch
    lda $d01f
    sta hw_bg
    jsr save_positions
    jsr read_controls
    jsr update_enemy
    jsr resolve_overlap
    jsr animate
    jsr publish_sprites
    jsr show_collision_state
    jmp @frame
wait_frame:
@seek: lda $d012
    cmp #$f8
    bne @seek
@leave: lda $d012
    cmp #$f8
    beq @leave
    rts

draw_arena:
    ldx #39
@horizontal:
    lda #$a0             ; reverse space is foreground
    sta SCREEN,x
    sta SCREEN+960,x
    lda #1
    sta COLOR,x
    sta COLOR+960,x
    dex
    bpl @horizontal
    ldx #1
@vertical:
    lda screen_row_lo,x
    sta zp_screen
    lda screen_row_hi,x
    sta zp_screen+1
    lda color_row_lo,x
    sta zp_color
    lda color_row_hi,x
    sta zp_color+1
    ldy #0
    lda #$a0
    sta (zp_screen),y
    lda #1
    sta (zp_color),y
    ldy #39
    lda #$a0
    sta (zp_screen),y
    lda #1
    sta (zp_color),y
    inx
    cpx #24
    bne @vertical
    rts
save_positions:
    lda player_x
    sta old_player_x
    lda player_y
    sta old_player_y
    lda enemy_x
    sta old_enemy_x
    rts

read_controls:
    lda #0
    sta move_flag
    lda JOY2
    and #%00010000
    bne @fire_up
    lda fire_latch
    bne @after_fire
    lda #1
    sta fire_latch
    lda priority_shadow
    eor #%00000001        ; toggle player priority
    sta priority_shadow
    jmp @after_fire
@fire_up:
    lda #0
    sta fire_latch
@after_fire:
    inc move_clock
    lda move_clock
    and #1
    bne @done
    lda JOY2
    lsr
    bcc move_up
    lsr
    bcc move_down
    lsr
    bcc move_left
    lsr
    bcc move_right
@done: rts
move_up:
    lda player_y
    cmp #WORLD_TOP
    beq move_done
    dec player_y
    jmp moved
move_down:
    lda player_y
    cmp #WORLD_BOTTOM
    beq move_done
    inc player_y
    jmp moved
move_left:
    lda player_x
    cmp #WORLD_LEFT
    beq move_done
    dec player_x
    jmp moved
move_right:
    lda player_x
    cmp #WORLD_RIGHT
    beq move_done
    inc player_x
moved:
    lda #1
    sta move_flag
move_done: rts

update_enemy:
    lda enemy_dx
    bmi @left
    lda enemy_x
    cmp #WORLD_RIGHT
    bcs @turn_left
    inc enemy_x
    rts
@turn_left:
    lda #$ff
    sta enemy_dx
@left:
    lda enemy_x
    cmp #100
    bcc @turn_right
    beq @turn_right
    dec enemy_x
    rts
@turn_right:
    lda #1
    sta enemy_dx
    inc enemy_x
    rts
resolve_overlap:
    jsr detect_overlap
    bcc no_hit
on_hit:
    lda #1
    sta soft_hit
    lda old_player_x
    sta player_x
    lda old_player_y
    sta player_y
    lda old_enemy_x
    sta enemy_x
    lda enemy_dx
    eor #$fe             ; $01 <-> $ff
    sta enemy_dx
    rts
no_hit:
    lda #0
    sta soft_hit
    rts

detect_overlap:
    lda enemy_y
    clc
    adc #21
    cmp player_y
    beq @no
    bcc @no
    lda player_y
    clc
    adc #21
    cmp enemy_y
    beq @no
    bcc @no
    lda enemy_x
    clc
    adc #24
    cmp player_x
    beq @no
    bcc @no
    lda player_x
    clc
    adc #24
    cmp enemy_x
    beq @no
    bcc @no
    sec
    rts
@no: clc
    rts
animate:
    inc anim_clock
    lda move_flag
    beq @player_idle
    lda anim_clock
    lsr
    lsr
    lsr
    and #1
    clc
    adc #P0_FRAME0
    sta SPR_PTR
    jmp @enemy
@player_idle:
    lda #P0_FRAME0
    sta SPR_PTR
@enemy:
    lda anim_clock
    lsr
    lsr
    lsr
    lsr
    and #1
    clc
    adc #P1_FRAME0
    sta SPR_PTR+1
    rts

publish_sprites:
    lda #0
    sta d010_shadow
    lda player_x
    clc
    adc #X_ORIGIN
    sta $d000
    bcc @p0_low
    lda d010_shadow
    ora #%00000001
    sta d010_shadow
@p0_low:
    lda player_y
    clc
    adc #Y_ORIGIN
    sta $d001
    lda enemy_x
    clc
    adc #X_ORIGIN
    sta $d002
    bcc @p1_low
    lda d010_shadow
    ora #%00000010
    sta d010_shadow
@p1_low:
    lda enemy_y
    clc
    adc #Y_ORIGIN
    sta $d003
    lda d010_shadow
    sta $d010             ; publish both ninth bits once
    lda priority_shadow
    sta $d01b
    rts

show_collision_state:
    lda #0
    sta $d020
    lda hw_bg
    and #%00000011
    beq @sprite
    lda #7
    sta $d020             ; yellow: hardware background
@sprite:
    lda hw_ss
    and #%00000011
    beq @software
    lda #8
    sta $d020             ; orange: hardware sprite pair
@software:
    lda soft_hit
    beq @done
    lda #2
    sta $d020             ; red: logical response applied
@done: rts
quit:
    lda old_d000
    sta $d000
    lda old_d001
    sta $d001
    lda old_d002
    sta $d002
    lda old_d003
    sta $d003
    lda old_d010
    sta $d010
    lda old_d015
    sta $d015
    lda old_d017
    sta $d017
    lda old_d018
    sta $d018
    lda old_d01b
    sta $d01b
    lda old_d01c
    sta $d01c
    lda old_d01d
    sta $d01d
    lda old_d025
    sta $d025
    lda old_d026
    sta $d026
    lda old_d027
    sta $d027
    lda old_d028
    sta $d028
    lda old_ptr0
    sta SPR_PTR
    lda old_ptr1
    sta SPR_PTR+1
    lda old_bank
    sta $dd00
    lda old_ddra
    sta $dd02
    lda old_border
    sta $d020
    lda old_bg
    sta $d021
    lda #$93
    jsr CHROUT
    rts
screen_row_lo:
!byte <(SCREEN+0*40),<(SCREEN+1*40),<(SCREEN+2*40)
!byte <(SCREEN+3*40),<(SCREEN+4*40),<(SCREEN+5*40)
!byte <(SCREEN+6*40),<(SCREEN+7*40),<(SCREEN+8*40)
!byte <(SCREEN+9*40),<(SCREEN+10*40),<(SCREEN+11*40)
!byte <(SCREEN+12*40),<(SCREEN+13*40),<(SCREEN+14*40)
!byte <(SCREEN+15*40),<(SCREEN+16*40),<(SCREEN+17*40)
!byte <(SCREEN+18*40),<(SCREEN+19*40),<(SCREEN+20*40)
!byte <(SCREEN+21*40),<(SCREEN+22*40),<(SCREEN+23*40)
!byte <(SCREEN+24*40)
screen_row_hi:
!byte >(SCREEN+0*40),>(SCREEN+1*40),>(SCREEN+2*40)
!byte >(SCREEN+3*40),>(SCREEN+4*40),>(SCREEN+5*40)
!byte >(SCREEN+6*40),>(SCREEN+7*40),>(SCREEN+8*40)
!byte >(SCREEN+9*40),>(SCREEN+10*40),>(SCREEN+11*40)
!byte >(SCREEN+12*40),>(SCREEN+13*40),>(SCREEN+14*40)
!byte >(SCREEN+15*40),>(SCREEN+16*40),>(SCREEN+17*40)
!byte >(SCREEN+18*40),>(SCREEN+19*40),>(SCREEN+20*40)
!byte >(SCREEN+21*40),>(SCREEN+22*40),>(SCREEN+23*40)
!byte >(SCREEN+24*40)
color_row_lo:
!byte <(COLOR+0*40),<(COLOR+1*40),<(COLOR+2*40)
!byte <(COLOR+3*40),<(COLOR+4*40),<(COLOR+5*40)
!byte <(COLOR+6*40),<(COLOR+7*40),<(COLOR+8*40)
!byte <(COLOR+9*40),<(COLOR+10*40),<(COLOR+11*40)
!byte <(COLOR+12*40),<(COLOR+13*40),<(COLOR+14*40)
!byte <(COLOR+15*40),<(COLOR+16*40),<(COLOR+17*40)
!byte <(COLOR+18*40),<(COLOR+19*40),<(COLOR+20*40)
!byte <(COLOR+21*40),<(COLOR+22*40),<(COLOR+23*40)
!byte <(COLOR+24*40)
color_row_hi:
!byte >(COLOR+0*40),>(COLOR+1*40),>(COLOR+2*40)
!byte >(COLOR+3*40),>(COLOR+4*40),>(COLOR+5*40)
!byte >(COLOR+6*40),>(COLOR+7*40),>(COLOR+8*40)
!byte >(COLOR+9*40),>(COLOR+10*40),>(COLOR+11*40)
!byte >(COLOR+12*40),>(COLOR+13*40),>(COLOR+14*40)
!byte >(COLOR+15*40),>(COLOR+16*40),>(COLOR+17*40)
!byte >(COLOR+18*40),>(COLOR+19*40),>(COLOR+20*40)
!byte >(COLOR+21*40),>(COLOR+22*40),>(COLOR+23*40)
!byte >(COLOR+24*40)
player_x:      !byte 0
player_y:      !byte 0
enemy_x:       !byte 0
enemy_y:       !byte 0
enemy_dx:      !byte 0
old_player_x:  !byte 0
old_player_y:  !byte 0
old_enemy_x:   !byte 0
move_flag:     !byte 0
move_clock:    !byte 0
anim_clock:    !byte 0
fire_latch:    !byte 0
priority_shadow: !byte 0
d010_shadow:   !byte 0
hw_ss:         !byte 0
hw_bg:         !byte 0
soft_hit:      !byte 0
old_d000: !byte 0
old_d001: !byte 0
old_d002: !byte 0
old_d003: !byte 0
old_d010: !byte 0
old_d015: !byte 0
old_d017: !byte 0
old_d018: !byte 0
old_d01b: !byte 0
old_d01c: !byte 0
old_d01d: !byte 0
old_d025: !byte 0
old_d026: !byte 0
old_d027: !byte 0
old_d028: !byte 0
old_ptr0: !byte 0
old_ptr1: !byte 0
old_bank: !byte 0
old_ddra: !byte 0
old_border: !byte 0
old_bg: !byte 0
frame_no: !byte 0
test_joy: !byte $ff
!ifdef TEST {
RIGHT = $f7                 ; joystick byte with bit 3 low
IDLE  = $ff
script:
    !fill 200, RIGHT        ; walk right, towards the enemy
    !fill 56, IDLE
}
* = SPR_DATA
player_frame0:
!byte %00000000,%00111100,%00000000
!byte %00000000,%11111111,%00000000
!byte %00000011,%11111111,%11000000
!byte %00001111,%11111111,%11110000
!byte %00111111,%11000011,%11111100
!byte %00111111,%11000011,%11111100
!byte %00111111,%11111111,%11111100
!byte %00001111,%11111111,%11110000
!byte %00000011,%11111111,%11000000
!byte %00000000,%11111111,%00000000
!byte %00000000,%00111100,%00000000
!byte %00000000,%11111111,%00000000
!byte %00000011,%11000011,%11000000
!byte %00001111,%00000000,%11110000
!byte %00001100,%00000000,%00110000
!byte %00110000,%00000000,%00001100
!byte %00110000,%00000000,%00001100
!byte %00001100,%00000000,%00110000
!byte %00001100,%00000000,%00110000
!byte %00110000,%00000000,%00001100
!byte %00110000,%00000000,%00001100
!fill 64-(*-player_frame0),0
player_frame1:
!byte %00000000,%00111100,%00000000
!byte %00000000,%11111111,%00000000
!byte %00000011,%11111111,%11000000
!byte %00001111,%11111111,%11110000
!byte %00111111,%11000011,%11111100
!byte %00111111,%11000011,%11111100
!byte %00111111,%11111111,%11111100
!byte %00001111,%11111111,%11110000
!byte %00000011,%11111111,%11000000
!byte %00000000,%11111111,%00000000
!byte %00000000,%00111100,%00000000
!byte %00000000,%11111111,%00000000
!byte %00000011,%11000011,%11000000
!byte %00001111,%00000000,%11110000
!byte %00110000,%00000000,%00001100
!byte %00110000,%00000000,%00001100
!byte %00001100,%00000000,%00110000
!byte %00001100,%00000000,%00110000
!byte %00000011,%00000000,%11000000
!byte %00000011,%00000000,%11000000
!byte %00001100,%00000000,%00110000
!fill 64-(*-player_frame1),0
enemy_frame0:
!byte %00000000,%00011000,%00000000
!byte %00000000,%01111110,%00000000
!byte %00000001,%11111111,%10000000
!byte %00000111,%11111111,%11100000
!byte %00011111,%10011001,%11111000
!byte %00111110,%00011000,%01111100
!byte %01111100,%00111100,%00111110
!byte %11111000,%01111110,%00011111
!byte %11110000,%11111111,%00001111
!byte %11100001,%11111111,%10000111
!byte %11000011,%11011011,%11000011
!byte %11000111,%10011001,%11100011
!byte %11001111,%00011000,%11110011
!byte %11011110,%00011000,%01111011
!byte %11111100,%00111100,%00111111
!byte %01111000,%01111110,%00011110
!byte %00110000,%11000011,%00001100
!byte %00000001,%10000001,%10000000
!byte %00000011,%00000000,%11000000
!byte %00000110,%00000000,%01100000
!byte %00001100,%00000000,%00110000
!fill 64-(*-enemy_frame0),0
enemy_frame1:
!byte %00000000,%00011000,%00000000
!byte %00000000,%01111110,%00000000
!byte %00000001,%11111111,%10000000
!byte %00000111,%11111111,%11100000
!byte %00011111,%10011001,%11111000
!byte %00111110,%00011000,%01111100
!byte %01111100,%00111100,%00111110
!byte %11111000,%01111110,%00011111
!byte %11110000,%11111111,%00001111
!byte %11100001,%11111111,%10000111
!byte %11000011,%11011011,%11000011
!byte %11000111,%10011001,%11100011
!byte %11001111,%00011000,%11110011
!byte %11011110,%00011000,%01111011
!byte %11111100,%00111100,%00111111
!byte %01111000,%01111110,%00011110
!byte %00011000,%11000011,%00011000
!byte %00001100,%10000001,%00110000
!byte %00000110,%00000000,%01100000
!byte %00000011,%00000000,%11000000
!byte %00000001,%10000001,%10000000
!fill 64-(*-enemy_frame1),0
