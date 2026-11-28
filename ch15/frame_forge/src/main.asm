!cpu 6510
!to "build/frame_forge.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

VIC         = $d000
SID         = $d400
!ifdef TEST {
JOY2        = test_joy
} else {
JOY2        = $dc00
}
SCREEN      = $0400
SPR_PTR     = $07f8
SPR_DATA    = $2000
PAL_FLAG    = $02a6
IRQ_VECTOR  = $0314
KERNAL_IRQ  = $ea31
KERNAL_EXIT = $ea81
CHROUT      = $ffd2
STOP        = $ffe1
FRAME_LINE  = 250
LOGICAL_HZ  = 50

ENTITY_COUNT = 6
PLAYER       = 0
NO_STATE     = $ff
TITLE        = 0
PLAY         = 1
PAUSE        = 2
GAME_OVER    = 3
ACTIVE       = 1
KIND_PLAYER  = 1
KIND_ENEMY   = 2

ACT_UP    = $01
ACT_DOWN  = $02
ACT_LEFT  = $04
ACT_RIGHT = $08
ACT_FIRE  = $10
EVENT_HIT = 1

zp_src = $fb
zp_dst = $fd

start:
    sei
    lda IRQ_VECTOR
    sta old_irq
    lda IRQ_VECTOR+1
    sta old_irq+1
    lda $d011
    sta old_d011
    lda $d012
    sta old_d012
    lda $d01a
    sta old_d01a
    lda $d015
    sta old_d015
    lda $d010
    sta old_d010
    lda $d01c
    sta old_d01c
    lda $d01d
    sta old_d01d
    lda $d017
    sta old_d017
    lda $d01b
    sta old_d01b
    ldx #3
@save_zp:
    lda zp_src,x
    sta old_zp,x
    dex
    bpl @save_zp
    ldx #5
@save_slots:
    lda SPR_PTR,x
    sta old_ptr,x
    lda $d027,x
    sta old_color,x
    dex
    bpl @save_slots

    jsr silence_sid
    jsr copy_sprites
    jsr select_standard
    jsr reset_world
    jsr print_panel
    jsr install_irq
    cli

main:
    jsr wait_frame
!ifdef TEST {
    ldx tick
    lda script,x
    sta test_joy
    inc tick
}
    jsr snapshot_input
    jsr run_fixed_step
    jsr apply_transition
    jsr render_world
    jsr STOP
    bne main

quit:
    sei
    lda #0
    sta $d01a
    lda #1
    sta $d019
    lda old_irq
    sta IRQ_VECTOR
    lda old_irq+1
    sta IRQ_VECTOR+1
    lda old_d011
    sta $d011
    lda old_d012
    sta $d012
    lda old_d01a
    sta $d01a
    lda old_d015
    sta $d015
    lda old_d010
    sta $d010
    lda old_d01c
    sta $d01c
    lda old_d01d
    sta $d01d
    lda old_d017
    sta $d017
    lda old_d01b
    sta $d01b
    ldx #5
@restore_slots:
    lda old_ptr,x
    sta SPR_PTR,x
    lda old_color,x
    sta $d027,x
    dex
    bpl @restore_slots
    ldx #3
@restore_zp:
    lda old_zp,x
    sta zp_src,x
    dex
    bpl @restore_zp
    jsr silence_sid
    cli
    lda #147
    jsr CHROUT
    rts

select_standard:
    lda PAL_FLAG
    beq @ntsc
    lda #50
    sta frame_hz
    rts
@ntsc:
    lda #60
    sta frame_hz
    rts

install_irq:
    sei
    lda #<irq
    sta IRQ_VECTOR
    lda #>irq
    sta IRQ_VECTOR+1
    lda #FRAME_LINE
    sta $d012
    lda $d011
    and #%01111111
    sta $d011
    lda #1
    sta $d019
    lda old_d01a
    ora #1
    sta $d01a
    rts

irq:
    lda $d019
    and #1
    beq @other
    lda #1
    sta $d019
    inc frame_token
    jmp KERNAL_EXIT
@other:
    jmp KERNAL_IRQ

wait_frame:
    lda frame_token
    cmp consumed_frame
    beq wait_frame
    sei
    lda frame_token
    sta consumed_frame
    cli
    rts

snapshot_input:
    lda JOY2
    eor #$ff
    and #$1f
    sta input_now
    eor input_prev
    sta input_changed
    and input_now
    sta input_pressed
    lda input_changed
    and input_prev
    sta input_released
    lda input_now
    sta input_prev
    rts

run_fixed_step:
    lda #0
    sta did_step
    lda sim_phase
    clc
    adc #LOGICAL_HZ
    sta sim_phase
    cmp frame_hz
    bcc @done
    sbc frame_hz
    sta sim_phase
    jsr update_game
    jsr audio_tick
    lda #1
    sta did_step
@done:
    rts

update_game:
    inc state_timer
    bne @dispatch
    inc state_timer+1
@dispatch:
    lda game_state
    beq update_title
    cmp #PLAY
    beq update_play
    cmp #PAUSE
    beq update_pause
    jmp update_game_over

update_title:
    lda input_pressed
    and #ACT_FIRE
    beq @done
    lda #PLAY
    sta requested_state
@done:
    rts

update_pause:
    lda input_pressed
    and #ACT_FIRE
    beq @done
    lda #PLAY
    sta requested_state
@done:
    rts

update_game_over:
    lda input_pressed
    and #ACT_FIRE
    beq @done
    lda #TITLE
    sta requested_state
@done:
    rts

update_play:
    lda input_pressed
    and #ACT_FIRE
    beq @continue
    lda #PAUSE
    sta requested_state
    rts
@continue:
    jsr prepare_next
    jsr update_player
    jsr update_enemies
    jsr detect_collisions
    jsr commit_entities
    inc game_timer
    bne @done
    inc game_timer+1
@done:
    rts

prepare_next:
    ldx #ENTITY_COUNT-1
@copy:
    lda ent_x_lo,x
    sta next_x_lo,x
    lda ent_x_hi,x
    sta next_x_hi,x
    lda ent_y,x
    sta next_y,x
    dex
    bpl @copy
    rts

update_player:
    lda input_now
    and #ACT_LEFT
    beq @right
    lda next_x_hi
    bne @sub_x
    lda next_x_lo
    cmp #26
    bcs @sub_x
    lda #24
    sta next_x_lo
    jmp @right
@sub_x:
    sec
    lda next_x_lo
    sbc #2
    sta next_x_lo
    lda next_x_hi
    sbc #0
    sta next_x_hi
@right:
    lda input_now
    and #ACT_RIGHT
    beq @up
    clc
    lda next_x_lo
    adc #2
    sta next_x_lo
    lda next_x_hi
    adc #0
    sta next_x_hi
    cmp #1
    bcc @up
    bne @clamp_right
    lda next_x_lo
    cmp #57
    bcc @up
@clamp_right:
    lda #56
    sta next_x_lo
    lda #1
    sta next_x_hi
@up:
    lda input_now
    and #ACT_UP
    beq @down
    lda next_y
    cmp #57
    bcs @sub_y
    lda #55
    sta next_y
    jmp @down
@sub_y:
    sec
    sbc #2
    sta next_y
@down:
    lda input_now
    and #ACT_DOWN
    beq @done
    clc
    lda next_y
    adc #2
    cmp #221
    bcc @store_y
    lda #220
@store_y:
    sta next_y
@done:
    rts

update_enemies:
    ldx #1
@enemy:
    lda ent_flags,x
    and #ACTIVE
    beq @next
    clc
    lda next_y,x
    adc ent_vy,x
    cmp #236
    bcc @store
    lda #48
@store:
    sta next_y,x
@next:
    inx
    cpx #ENTITY_COUNT
    bne @enemy
    rts

detect_collisions:
    lda #$ff
    sta collision_entity
    ldx #1
@candidate:
    lda ent_flags,x
    and #ACTIVE
    beq @next
    lda next_x_hi,x
    cmp next_x_hi
    bne @next
    lda next_x_lo,x
    sec
    sbc next_x_lo
    bcs @x_abs
    eor #$ff
    clc
    adc #1
@x_abs:
    cmp #20
    bcs @next
    lda next_y,x
    sec
    sbc next_y
    bcs @y_abs
    eor #$ff
    clc
    adc #1
@y_abs:
    cmp #18
    bcs @next
    stx collision_entity
    lda #GAME_OVER
    sta requested_state
    lda #EVENT_HIT
    jsr post_audio_event
    rts
@next:
    inx
    cpx #ENTITY_COUNT
    bne @candidate
    rts

commit_entities:
    ldx #ENTITY_COUNT-1
@copy:
    lda next_x_lo,x
    sta ent_x_lo,x
    lda next_x_hi,x
    sta ent_x_hi,x
    lda next_y,x
    sta ent_y,x
    dex
    bpl @copy
    inc world_revision
    rts

apply_transition:
    lda requested_state
    cmp #NO_STATE
    beq @done
    sta transition_target
    lda #NO_STATE
    sta requested_state
    lda transition_target
    cmp #PLAY
    bne @publish
    lda game_state
    cmp #TITLE
    beq @reset
    cmp #GAME_OVER
    bne @publish
@reset:
    jsr reset_entities
@publish:
    lda transition_target
    sta game_state
    lda #0
    sta state_timer
    sta state_timer+1
    jsr show_state
@done:
    rts

reset_world:
    lda #0
    sta frame_token
    sta consumed_frame
    sta sim_phase
    sta input_prev
    sta input_now
    sta input_pressed
    sta input_released
    sta game_timer
    sta game_timer+1
    sta state_timer
    sta state_timer+1
    sta audio_event
    sta audio_timer
    sta world_revision
    lda #TITLE
    sta game_state
    lda #NO_STATE
    sta requested_state
    jsr reset_entities
    rts

reset_entities:
    ldx #ENTITY_COUNT-1
@copy:
    lda init_x_lo,x
    sta ent_x_lo,x
    sta next_x_lo,x
    lda init_x_hi,x
    sta ent_x_hi,x
    sta next_x_hi,x
    lda init_y,x
    sta ent_y,x
    sta next_y,x
    lda init_vy,x
    sta ent_vy,x
    lda init_kind,x
    sta ent_kind,x
    lda #ACTIVE
    sta ent_flags,x
    dex
    bpl @copy
    rts

post_audio_event:
    ldx audio_event
    bne @full
    sta audio_event
@full:
    rts

audio_tick:
    lda audio_timer
    beq @consume
    dec audio_timer
    bne @consume
    lda #$80
    sta SID+18
@consume:
    lda audio_event
    beq @done
    lda #0
    sta audio_event
    lda #$00
    sta SID+14
    lda #$20
    sta SID+15
    lda #$02
    sta SID+19
    lda #$83
    sta SID+20
    lda #$81
    sta SID+18
    lda #12
    sta audio_timer
@done:
    rts

render_world:
    lda #0
    sta render_msb
    sta render_enable
    ldx #0
    ldy #0
@entity:
    lda ent_flags,y
    and #ACTIVE
    beq @hidden
    lda render_enable
    ora slot_bits,y
    sta render_enable
    lda ent_x_lo,y
    sta VIC,x
    lda ent_y,y
    sta VIC+1,x
    lda ent_x_hi,y
    beq @pointer
    lda render_msb
    ora slot_bits,y
    sta render_msb
@pointer:
    lda ent_kind,y
    cmp #KIND_PLAYER
    bne @enemy_ptr
    lda #$80
    bne @store_ptr
@enemy_ptr:
    lda #$81
@store_ptr:
    sta SPR_PTR,y
    lda sprite_colors,y
    sta $d027,y
@hidden:
    inx
    inx
    iny
    cpy #ENTITY_COUNT
    bne @entity
    lda render_msb
    sta $d010
    lda render_enable
    sta $d015
    rts

show_state:
    ldx #11
    lda #32
@clear:
    sta SCREEN+200,x        ; row 5 (the first edition used row 2, inside the panel)
    dex
    bpl @clear
    lda game_state
    tax
    lda state_text_lo,x
    sta zp_src
    lda state_text_hi,x
    sta zp_src+1
    ldy #0
@copy:
    lda (zp_src),y
    beq @done
    sta SCREEN+200,y
    iny
    bne @copy
@done:
    rts

print_panel:
    lda #147
    jsr CHROUT
    ldx #0
@print:
    lda panel_text,x
    beq @done
    jsr CHROUT
    inx
    bne @print
@done:
    jsr show_state
    rts

copy_sprites:
    lda #<sprite_data
    sta zp_src
    lda #>sprite_data
    sta zp_src+1
    lda #<SPR_DATA
    sta zp_dst
    lda #>SPR_DATA
    sta zp_dst+1
    ldy #0
@byte:
    lda (zp_src),y
    sta (zp_dst),y
    iny
    cpy #128
    bne @byte
    rts

silence_sid:
    lda #0
    ldx #0
@clear:
    sta SID,x
    inx
    cpx #25
    bne @clear
    lda #$0f
    sta SID+$18
    rts

slot_bits:
!byte 1,2,4,8,16,32
sprite_colors:
!byte 1,2,5,7,8,10

init_x_lo:
!byte 160,40,80,120,180,230
init_x_hi:
!byte 0,0,0,0,0,0
init_y:
!byte 200,55,80,105,130,155
init_vy:
!byte 0,1,2,1,2,1
init_kind:
!byte KIND_PLAYER,KIND_ENEMY,KIND_ENEMY
!byte KIND_ENEMY,KIND_ENEMY,KIND_ENEMY

state_text_lo:
!byte <text_title,<text_play,<text_pause,<text_over
state_text_hi:
!byte >text_title,>text_play,>text_pause,>text_over
text_title: !scr "title", 0      ; lower case: see Chapter 1
text_play:  !scr "play", 0
text_pause: !scr "pause", 0
text_over:  !scr "game over", 0

panel_text:
!text "FRAME FORGE",13
!text "FIRE: START / PAUSE / RESUME",13
!text "JOYSTICK 2: MOVE",13
!text "RUN/STOP: EXIT",13,0

tick:            !byte 0
test_joy:        !byte $ff
!ifdef TEST {
script:
    !fill 30, $ff           ; TITLE
    !fill 2, $ef            ; fire -> PLAY
    !fill 10, $f7           ; right: x 160 -> 180
    !fill 8, $ff
    !fill 2, $ef            ; fire -> PAUSE
    !fill 30, $ff
    !fill 2, $ef            ; fire -> PLAY
    !fill 120, $ff          ; an enemy reaches the player: GAME OVER
    !fill 2, $ef            ; fire -> TITLE
    !fill 50, $ff
}
frame_hz:        !byte 0
frame_token:     !byte 0
consumed_frame:  !byte 0
sim_phase:       !byte 0
did_step:        !byte 0
input_now:       !byte 0
input_prev:      !byte 0
input_changed:   !byte 0
input_pressed:   !byte 0
input_released:  !byte 0
game_state:      !byte 0
requested_state: !byte 0
transition_target: !byte 0
state_timer:     !word 0
game_timer:      !word 0
audio_event:     !byte 0
audio_timer:     !byte 0
collision_entity: !byte 0
world_revision:  !byte 0
render_msb:      !byte 0
render_enable:   !byte 0

ent_x_lo:    !fill ENTITY_COUNT,0
ent_x_hi:    !fill ENTITY_COUNT,0
ent_y:       !fill ENTITY_COUNT,0
ent_vx:      !fill ENTITY_COUNT,0
ent_vy:      !fill ENTITY_COUNT,0
ent_kind:    !fill ENTITY_COUNT,0
ent_flags:   !fill ENTITY_COUNT,0
next_x_lo:   !fill ENTITY_COUNT,0
next_x_hi:   !fill ENTITY_COUNT,0
next_y:      !fill ENTITY_COUNT,0

old_irq:     !word 0
old_d011:    !byte 0
old_d012:    !byte 0
old_d01a:    !byte 0
old_d015:    !byte 0
old_d010:    !byte 0
old_d01c:    !byte 0
old_d01d:    !byte 0
old_d017:    !byte 0
old_d01b:    !byte 0
old_zp:      !fill 4,0
old_ptr:     !fill 6,0
old_color:   !fill 6,0

sprite_data:
!byte %00000000,%01111110,%00000000
!byte %00000001,%11111111,%10000000
!byte %00000011,%11011011,%11000000
!byte %00000111,%11111111,%11100000
!byte %00000111,%00111100,%11100000
!byte %00001111,%11111111,%11110000
!byte %00001110,%11111111,%01110000
!byte %00011111,%11111111,%11111000
!byte %00011111,%01111110,%11111000
!byte %00111111,%11111111,%11111100
!byte %00111100,%11111111,%00111100
!byte %00111000,%11111111,%00011100
!byte %00011000,%11111111,%00011000
!byte %00011000,%01111110,%00011000
!byte %00011000,%00111100,%00011000
!byte %00111100,%01111110,%00111100
!byte %01111110,%11011011,%01111110
!byte %11011011,%10011001,%11011011
!byte %10011001,%00011000,%10011001
!byte %00011000,%00111100,%00011000
!byte %00111100,%01111110,%00111100
!byte 0
!byte %00000000,%00111100,%00000000
!byte %00000000,%11111111,%00000000
!byte %00000001,%11111111,%10000000
!byte %00000011,%11100111,%11000000
!byte %00000111,%11000011,%11100000
!byte %00001111,%10011001,%11110000
!byte %00011111,%00111100,%11111000
!byte %00111110,%01111110,%01111100
!byte %01111100,%11111111,%00111110
!byte %01111001,%11111111,%10011110
!byte %11110011,%11111111,%11001111
!byte %11100111,%11011011,%11100111
!byte %11001111,%10011001,%11110011
!byte %10011111,%00111100,%11111001
!byte %00111110,%01111110,%01111100
!byte %01111100,%11111111,%00111110
!byte %11111001,%11111111,%10011111
!byte %11110011,%11000011,%11001111
!byte %01100111,%10000001,%11100110
!byte %00111111,%00000000,%11111100
!byte %00011110,%00000000,%01111000
!byte 0
