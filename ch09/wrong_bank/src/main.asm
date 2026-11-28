!cpu 6510
!to "build/wrong_bank.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

SCREEN  = $0400
COLOR   = $d800
CHARSET = $2000
JOY2    = $dc00
CHROUT  = $ffd2
STOP    = $ffe1

TILE_BLANK  = 0
TILE_WALL   = 1
TILE_FLOOR  = 2
TILE_DOOR   = 3
TILE_PLAYER = 4
ROOM_X = 10
ROOM_Y = 6
ROOM_W = 20
ROOM_H = 12
zp_screen = $fb
zp_color  = $fd
start:
    lda $d011
    bmi start             ; sample below raster 256
    sta old_d011
    lda $d016
    sta old_d016
    lda $d018
    sta old_d018
    lda $dd00
    sta old_bank
    lda $dd02
    sta old_ddra
    lda $d020
    sta old_border
    lda $d021
    sta old_bg0
    lda $d022
    sta old_bg1
    lda $d023
    sta old_bg2

    lda $dd02
    ora #%00000011        ; bank bits are outputs
    sta $dd02
    lda $dd00
    and #%11111100
                          ; BUG: bits stay %00 = bank 3, $C000-$FFFF
    sta $dd00
    lda old_d011
    and #%10011111        ; ECM=0, BMM=0
    sta $d011
    lda old_d016
    ora #%00010000        ; mixed multicolor chars
    sta $d016
    lda #$18              ; screen $0400, chars $2000
    sta $d018
    lda #0
    sta $d020
    sta $d021
    lda #6
    sta $d022             ; shared multicolor 1
    lda #2
    sta $d023             ; shared multicolor 2
    lda #10
    sta player_x
    lda #6
    sta player_y
    lda #0
    sta fire_latch
    sta move_clock
    jsr clear_screen
    jsr render_room
    jsr draw_player
@frame:
    jsr wait_frame
    jsr STOP
    beq quit
    jsr draw_under_player
    jsr read_controls
    jsr draw_player
    jmp @frame

quit:
    lda old_d018
    sta $d018
    lda old_d016
    sta $d016
    lda old_d011
    sta $d011
    lda old_bank
    sta $dd00
    lda old_ddra
    sta $dd02
    lda old_border
    sta $d020
    lda old_bg0
    sta $d021
    lda old_bg1
    sta $d022
    lda old_bg2
    sta $d023
    lda #$93
    jsr CHROUT
    rts

wait_frame:
@seek: lda $d012
    cmp #$f8
    bne @seek
@leave: lda $d012
    cmp #$f8
    beq @leave
    rts

clear_screen:
    ldx #0
    lda #TILE_BLANK
@screen:
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$300,x
    dex
    bne @screen
    ldx #0
    lda #1
@color:
    sta COLOR,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$300,x
    dex
    bne @color
    rts
render_room:
    lda #0
    sta room_row
    sta map_index
@row:
    ldx room_row
    lda screen_row_lo+ROOM_Y,x
    clc
    adc #ROOM_X
    sta zp_screen
    lda screen_row_hi+ROOM_Y,x
    adc #0
    sta zp_screen+1
    lda color_row_lo+ROOM_Y,x
    clc
    adc #ROOM_X
    sta zp_color
    lda color_row_hi+ROOM_Y,x
    adc #0
    sta zp_color+1
    lda #0
    sta room_col
@col:
    ldy map_index
    lda room_map,y
    sta tile_value
    ldy room_col
    sta (zp_screen),y
    ldy tile_value
    lda tile_color,y
    ldy room_col
    sta (zp_color),y
    inc map_index
    inc room_col
    lda room_col
    cmp #ROOM_W
    bne @col
    inc room_row
    lda room_row
    cmp #ROOM_H
    bne @row
    rts
player_cell_ptr:
    lda player_x
    clc
    adc #ROOM_X
    sta cell_col
    ldx player_y
    lda screen_row_lo+ROOM_Y,x
    clc
    adc cell_col
    sta zp_screen
    lda screen_row_hi+ROOM_Y,x
    adc #0
    sta zp_screen+1
    lda color_row_lo+ROOM_Y,x
    clc
    adc cell_col
    sta zp_color
    lda color_row_hi+ROOM_Y,x
    adc #0
    sta zp_color+1
    rts

tile_under_player:
    ldx player_y
    lda mul20,x
    clc
    adc player_x
    tay
    lda room_map,y
    rts

draw_under_player:
    jsr player_cell_ptr
    jsr tile_under_player
    ldy #0
    sta (zp_screen),y
    tax
    lda tile_color,x
    sta (zp_color),y
    rts

draw_player:
    jsr player_cell_ptr
    ldy #0
    lda #TILE_PLAYER
    sta (zp_screen),y
    lda #15              ; bit 3 enables multicolor
    sta (zp_color),y
    rts
read_controls:
    lda JOY2
    and #%00010000
    bne @fire_up
    lda fire_latch
    bne @move
    lda #1
    sta fire_latch
    inc $d021
    lda $d021
    and #$0f
    sta $d021
    jmp @move
@fire_up:
    lda #0
    sta fire_latch
@move:
    inc move_clock
    lda move_clock
    and #7
    bne @done
    lda JOY2
    lsr
    bcc try_up
    lsr
    bcc try_down
    lsr
    bcc try_left
    lsr
    bcc try_right
@done: rts

try_up: dec player_y
    jsr reject_wall
    bcc @ok
    inc player_y
@ok: rts
try_down: inc player_y
    jsr reject_wall
    bcc @ok
    dec player_y
@ok: rts
try_left: dec player_x
    jsr reject_wall
    bcc @ok
    inc player_x
@ok: rts
try_right: inc player_x
    jsr reject_wall
    bcc @ok
    dec player_x
@ok: rts
reject_wall:
    jsr tile_under_player
    cmp #TILE_WALL
    beq @blocked
    clc
    rts
@blocked: sec
    rts

tile_color: !byte 0,3,5,7,15
mul20: !byte 0,20,40,60,80,100,120,140,160,180,200,220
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

room_map:
!byte 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
!byte 1,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,1
!byte 1,2,1,1,1,2,2,2,2,2,2,2,2,2,1,1,1,2,2,1
!byte 1,2,1,2,2,2,1,1,1,2,2,1,1,1,2,2,1,2,2,1
!byte 1,2,1,2,2,2,2,2,1,2,2,1,2,2,2,2,1,2,2,1
!byte 1,2,2,2,1,1,1,2,1,2,2,1,2,1,1,1,1,2,2,1
!byte 1,2,2,2,2,2,1,2,2,2,2,2,2,1,2,2,2,2,2,3
!byte 1,2,1,1,1,2,1,1,1,1,1,1,1,1,2,1,1,1,2,1
!byte 1,2,2,2,1,2,2,2,2,2,2,2,2,2,2,1,2,2,2,1
!byte 1,2,2,2,1,1,1,1,2,1,1,1,1,1,1,1,2,2,2,1
!byte 1,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,1
!byte 1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1
room_row:   !byte 0
room_col:   !byte 0
map_index:  !byte 0
tile_value: !byte 0
cell_col:   !byte 0
player_x:   !byte 0
player_y:   !byte 0
fire_latch: !byte 0
move_clock: !byte 0
old_d011:   !byte 0
old_d016:   !byte 0
old_d018:   !byte 0
old_bank:   !byte 0
old_ddra:   !byte 0
old_border: !byte 0
old_bg0:    !byte 0
old_bg1:    !byte 0
old_bg2:    !byte 0

* = CHARSET
; 0 blank
!byte $00,$00,$00,$00,$00,$00,$00,$00
; 1 wall, high resolution
!byte $ff,$81,$bd,$a5,$a5,$bd,$81,$ff
; 2 floor, high resolution
!byte $00,$00,$10,$00,$00,$01,$00,$00
; 3 door, high resolution
!byte $7e,$42,$5a,$5a,$5a,$42,$42,$7e
; 4 player, multicolor bit pairs
!byte %00111100,%01111110,%11011011,%11111111
!byte %11111111,%00111100,%01100110,%11000011
!fill $800-(*-CHARSET),0
