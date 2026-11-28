!cpu 6510
!to "build/early.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

SCREEN      = $0400
COLOR       = $d800
!ifdef TEST {
JOY2        = test_joy
} else {
JOY2        = $dc00
}
CHROUT      = $ffd2
STOP        = $ffe1
IRQ_VECTOR  = $0314
KERNAL_IRQ  = $ea31
KERNAL_EXIT = $ea81
SPR_DATA    = $3000
SPR_FRAME   = $c0

ACTOR_COUNT = 18
PLAYER_ID   = 17
MAX_JOBS    = 16
TOP_LINE    = 50
MID_LINE    = 100         ; BUG: batch 0 is drawn until line 136
FRAME_LINE  = 250

S_XLO    = 0
S_Y      = 16
S_XHI    = 32
S_COLOR  = 48
S_FRAME  = 64
S_MSB    = 80
S_ENABLE = 82
S_SIZE   = 84
zp_sched = $f7
zp_read  = $f9

start:
    sei
    ldx #0
@save_xy:
    lda $d000,x
    sta old_xy,x
    inx
    cpx #16
    bne @save_xy
    ldx #0
@save_colors:
    lda $d027,x
    sta old_colors,x
    lda SCREEN+$03f8,x
    sta old_pointers,x
    inx
    cpx #8
    bne @save_colors
    lda $d010
    sta old_d010
    lda $d011
    sta old_d011
    lda $d012
    sta old_d012
    lda $d015
    sta old_d015
    lda $d017
    sta old_d017
    lda $d018
    sta old_d018
    lda $d01a
    sta old_d01a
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

    lda $dd02
    ora #%00000011
    sta $dd02
    lda $dd00
    and #%11111100
    ora #%00000011        ; VIC bank 0
    sta $dd00
    lda old_d011
    and #%01111111
    sta d011_shadow
    lda #$14              ; screen $0400, ROM chars
    sta $d018
    lda #0
    sta $d020
    sta $d021
    sta $d017
    sta $d01b
    sta $d01c
    sta $d01d
    lda #6
    sta $d025
    lda #14
    sta $d026
    jsr clear_screen
    jsr draw_panel
    lda #<schedule_a
    sta active_sched
    lda #>schedule_a
    sta active_sched+1
    lda #<schedule_b
    sta back_sched
    lda #>schedule_b
    sta back_sched+1
    lda #1
    sta reserve_player
    lda #0
    sta fire_latch
    sta pending_ready
    sta frame_token
    sta irq_phase
    jsr build_initial
    jsr install_irq
    cli

@main:
    jsr wait_frame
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
    jsr move_enemies
    jsr build_back
    jmp @main

wait_frame:
    lda frame_token
@wait:
    cmp frame_token
    beq @wait
    rts

build_initial:
    lda active_sched
    sta zp_sched
    lda active_sched+1
    sta zp_sched+1
    jsr build_schedule
    rts
read_controls:
    lda JOY2
    sta joy_sample
    and #%00000100
    bne @not_left
    jsr player_left
@not_left:
    lda joy_sample
    and #%00001000
    bne @not_right
    jsr player_right
@not_right:
    lda joy_sample
    and #%00010000
    bne @fire_up
    lda fire_latch
    bne @done
    lda #1
    sta fire_latch
    lda reserve_player
    eor #1
    sta reserve_player
    jsr show_policy
    rts
@fire_up:
    lda #0
    sta fire_latch
@done:
    rts

player_left:
    lda actor_xhi+PLAYER_ID
    bne @move
    lda actor_xlo+PLAYER_ID
    cmp #24
    beq @done
@move:
    lda actor_xlo+PLAYER_ID
    bne @low
    dec actor_xhi+PLAYER_ID
@low:
    dec actor_xlo+PLAYER_ID
@done:
    rts
player_right:
    lda actor_xhi+PLAYER_ID
    beq @move
    lda actor_xlo+PLAYER_ID
    cmp #63               ; x=319
    beq @done
@move:
    inc actor_xlo+PLAYER_ID
    bne @done
    inc actor_xhi+PLAYER_ID
@done:
    rts

move_enemies:
    ldx #0
@next:
    lda actor_dx,x
    bmi @left
    inc actor_xlo,x
    lda actor_xlo,x
    cmp #224
    bcc @advance
    lda #$ff
    sta actor_dx,x
    jmp @advance
@left:
    dec actor_xlo,x
    lda actor_xlo,x
    cmp #32
    bcs @advance
    lda #1
    sta actor_dx,x
@advance:
    inx
    cpx #PLAYER_ID
    bne @next
    rts
build_back:
    lda pending_ready
    bne @done              ; consumer still owns it
    lda back_sched
    sta zp_sched
    lda back_sched+1
    sta zp_sched+1
    jsr build_schedule
    lda #1                 ; publish last
    sta pending_ready
@done:
    rts

build_schedule:
    lda #0
    sta job_count
    ldy #S_MSB
    sta (zp_sched),y
    iny
    sta (zp_sched),y
    ldy #S_ENABLE
    sta (zp_sched),y
    iny
    sta (zp_sched),y

    lda reserve_player
    beq @raw_capacity
    lda #15
    bne @set_limit
@raw_capacity:
    lda #16
@set_limit:
    sta enemy_limit
    lda #0
    sta actor_id
@scan:
    ldx actor_id
    lda actor_y,x
    cmp #56
    bcc @reject
    cmp #240
    bcs @reject
    lda job_count
    cmp enemy_limit
    bcs @reject
    jsr append_actor
@reject:
    inc actor_id
    lda actor_id
    cmp #PLAYER_ID
    bne @scan

    lda reserve_player
    beq @finish
    lda #PLAYER_ID
    sta actor_id
    jsr append_actor
@finish:
    rts

append_actor:
    lda job_count
    cmp #MAX_JOBS
    bcs @full
    tay
    ldx actor_id
    lda actor_xlo,x
    sta (zp_sched),y
    tya
    clc
    adc #S_Y
    tay
    lda actor_y,x
    sta (zp_sched),y
    tya
    clc
    adc #S_XHI-S_Y
    tay
    lda actor_xhi,x
    sta (zp_sched),y
    tya
    clc
    adc #S_COLOR-S_XHI
    tay
    lda actor_color,x
    sta (zp_sched),y
    tya
    clc
    adc #S_FRAME-S_COLOR
    tay
    lda actor_frame,x
    sta (zp_sched),y

    ldx job_count
    txa
    and #7
    tax
    lda slot_bits,x
    sta bit_work
    lda job_count
    lsr
    lsr
    lsr
    tax                     ; batch 0 or 1
    txa
    clc
    adc #S_ENABLE
    tay
    lda (zp_sched),y
    ora bit_work
    sta (zp_sched),y

    ldy actor_id
    lda actor_xhi,y
    beq @no_msb
    txa
    clc
    adc #S_MSB
    tay
    lda (zp_sched),y
    ora bit_work
    sta (zp_sched),y
@no_msb:
    inc job_count
@full:
    rts
install_irq:
    lda #<raster_irq
    sta IRQ_VECTOR
    lda #>raster_irq
    sta IRQ_VECTOR+1
    lda #TOP_LINE
    jsr schedule_line
    lda #1
    sta $d019              ; acknowledge old raster
    lda old_d01a
    ora #1
    sta $d01a
    rts

schedule_line:
    sta $d012
    lda d011_shadow
    and #%01111111         ; all project lines <256
    sta $d011
    rts

raster_irq:
    lda $d019
    and #1
    beq @other
    sta $d019
    lda irq_phase
    beq @top
    cmp #1
    beq @middle
    jmp @frame
@top:
    lda #0
    jsr load_batch
    lda #1
    sta irq_phase
    lda #MID_LINE
    jsr schedule_line
    jmp KERNAL_EXIT
@middle:
    lda #8
    jsr load_batch
    lda #2
    sta irq_phase
    lda #FRAME_LINE
    jsr schedule_line
    jmp KERNAL_EXIT

@frame:
    jsr commit_schedule
    inc frame_token
    lda #0
    sta irq_phase
    lda #TOP_LINE
    jsr schedule_line
    jmp KERNAL_EXIT
@other:
    jmp KERNAL_IRQ

commit_schedule:
    lda pending_ready
    beq @done
    lda active_sched
    pha
    lda active_sched+1
    pha
    lda back_sched
    sta active_sched
    lda back_sched+1
    sta active_sched+1
    pla
    sta back_sched+1
    pla
    sta back_sched
    lda #0
    sta pending_ready
@done:
    rts
load_batch:
    sta source_index
    lda active_sched
    sta zp_read
    lda active_sched+1
    sta zp_read+1
    lda #0
    sta slot_index
@slot:
    ldy source_index
    lda (zp_read),y
    sta temp_x
    tya
    clc
    adc #S_Y
    tay
    lda (zp_read),y
    sta temp_y
    tya
    clc
    adc #S_COLOR-S_Y
    tay
    lda (zp_read),y
    sta temp_color
    tya
    clc
    adc #S_FRAME-S_COLOR
    tay
    lda (zp_read),y
    sta temp_frame

    ldx slot_index
    lda sprite_offsets,x
    tax
    lda temp_x
    sta $d000,x
    lda temp_y
    sta $d001,x
    ldx slot_index
    lda temp_color
    sta $d027,x
    lda temp_frame
    sta SCREEN+$03f8,x
    inc source_index
    inc slot_index
    lda slot_index
    cmp #8
    bne @slot

    lda source_index
    cmp #8
    beq @batch_zero
    ldy #S_MSB+1
    lda (zp_read),y
    sta $d010
    ldy #S_ENABLE+1
    lda (zp_read),y
    sta $d015
    rts
@batch_zero:
    ldy #S_MSB
    lda (zp_read),y
    sta $d010
    ldy #S_ENABLE
    lda (zp_read),y
    sta $d015
    rts

clear_screen:
    ldx #0
    lda #32
@clear:
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$300,x
    inx
    bne @clear
    ldx #0
    lda #1
@color:
    sta COLOR,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$300,x
    inx
    bne @color
    rts

draw_panel:
    ldx #0
@title:
    lda title_text,x
    beq @policy
    sta SCREEN+41,x
    inx
    bne @title
@policy:
    jsr show_policy
    rts

show_policy:
    ldx #0
    lda reserve_player
    beq @raw
@reserved:
    lda reserve_text,x
    beq @done
    sta SCREEN+81,x
    inx
    bne @reserved
@raw:
    lda raw_text,x
    beq @done
    sta SCREEN+81,x
    inx
    bne @raw
@done:
    rts

quit:
    sei
    lda $d01a
    and #%11111110
    sta $d01a
    lda #1
    sta $d019
    lda old_irq
    sta IRQ_VECTOR
    lda old_irq+1
    sta IRQ_VECTOR+1
    ldx #0
@restore_xy:
    lda old_xy,x
    sta $d000,x
    inx
    cpx #16
    bne @restore_xy
    ldx #0
@restore_colors:
    lda old_colors,x
    sta $d027,x
    lda old_pointers,x
    sta SCREEN+$03f8,x
    inx
    cpx #8
    bne @restore_colors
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
    lda old_d025
    sta $d025
    lda old_d026
    sta $d026
    lda old_d018
    sta $d018
    lda old_d012
    sta $d012
    lda old_d011
    sta $d011
    lda old_d01a
    sta $d01a
    lda old_border
    sta $d020
    lda old_bg
    sta $d021
    lda old_bank
    sta $dd00
    lda old_ddra
    sta $dd02
    cli
    lda #$93
    jsr CHROUT
    rts

slot_bits:
!byte 1,2,4,8,16,32,64,128
sprite_offsets:
!byte 0,2,4,6,8,10,12,14

title_text:
!scr "multiplex convoy - joy2 moves player"
!byte 0
reserve_text:
!scr "fire: reserve player  "
!byte 0
raw_text:
!scr "fire: raw y order     "
!byte 0

actor_xlo:
!byte 40,64,88,112,136,160,184,208
!byte 48,72,96,120,144,168,192,216
!byte 80,160
actor_xhi:
!fill ACTOR_COUNT,0
actor_y:
!byte 60,68,76,84,92,100,108,116
!byte 160,168,176,184,192,200,208,216
!byte 224,232
actor_color:
!byte 2,3,4,5,7,8,9,10
!byte 2,3,4,5,7,8,9,10
!byte 12,1
actor_frame:
!fill ACTOR_COUNT,SPR_FRAME
actor_dx:
!byte 1,$ff,1,$ff,1,$ff,1,$ff
!byte $ff,1,$ff,1,$ff,1,$ff,1
!byte 1,0

tick:     !byte 0
test_joy: !byte $ff
!ifdef TEST {
script:
    !fill 100, $ff
    !fill 3, $ef            ; fire: switch to raw Y order
    !fill 153, $ff
}
schedule_a: !fill S_SIZE,0
schedule_b: !fill S_SIZE,0

active_sched:  !word 0
back_sched:    !word 0
old_irq:       !word 0
pending_ready: !byte 0
frame_token:   !byte 0
irq_phase:     !byte 0
reserve_player: !byte 1
fire_latch:    !byte 0
joy_sample:    !byte 0
job_count:     !byte 0
enemy_limit:   !byte 0
actor_id:      !byte 0
slot_index:    !byte 0
source_index:  !byte 0
bit_work:      !byte 0
temp_x:        !byte 0
temp_y:        !byte 0
temp_color:    !byte 0
temp_frame:    !byte 0
d011_shadow:   !byte 0

old_xy:       !fill 16,0
old_colors:   !fill 8,0
old_pointers: !fill 8,0
old_d010:   !byte 0
old_d011:   !byte 0
old_d012:   !byte 0
old_d015:   !byte 0
old_d017:   !byte 0
old_d018:   !byte 0
old_d01a:   !byte 0
old_d01b:   !byte 0
old_d01c:   !byte 0
old_d01d:   !byte 0
old_d025:   !byte 0
old_d026:   !byte 0
old_border: !byte 0
old_bg:     !byte 0
old_bank:   !byte 0
old_ddra:   !byte 0

* = SPR_DATA
convoy_frame:
!byte %00000000,%00111100,%00000000
!byte %00000000,%11111111,%00000000
!byte %00000011,%11111111,%11000000
!byte %00001111,%10011001,%11110000
!byte %00111110,%00000000,%01111100
!byte %01111000,%00111100,%00011110
!byte %11110000,%11111111,%00001111
!byte %11100001,%11111111,%10000111
!byte %11100011,%11000011,%11000111
!byte %11100111,%10000001,%11100111
!byte %11100111,%10000001,%11100111
!byte %11100011,%11000011,%11000111
!byte %11100001,%11111111,%10000111
!byte %11110000,%11111111,%00001111
!byte %01111000,%00111100,%00011110
!byte %00111110,%00000000,%01111100
!byte %00001111,%10011001,%11110000
!byte %00000011,%11111111,%11000000
!byte %00000000,%11111111,%00000000
!byte %00000000,%00111100,%00000000
!byte %00000000,%00011000,%00000000
!fill 64-(*-convoy_frame),0
