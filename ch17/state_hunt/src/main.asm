!cpu 6510
!to "build/state_hunt.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

VIC          = $d000
SCREEN       = $0400
COLOR        = $d800
!ifdef TEST {
JOY2         = test_joy
} else {
JOY2         = $dc00
}
SPR_PTR      = $07f8
SPR_DATA     = $3000
CHROUT       = $ffd2
STOP         = $ffe1
FRAME_LINE   = 250

ENEMY_COUNT  = 5
SPRITE_COUNT = 6
PLAYER_SLOT  = 0

KIND_GUARD   = 0
KIND_SENTRY  = 1
KIND_WANDER  = 2
KIND_COUNT   = 3

STATE_PATROL  = 0
STATE_ALERT   = 1
STATE_CHASE   = 2
STATE_SEARCH  = 3
STATE_STUNNED = 4
STATE_COUNT   = 5

SENSE_HEARD  = $01
SENSE_SEEN   = $02

ACT_UP       = $01
ACT_DOWN     = $02
ACT_LEFT     = $04
ACT_RIGHT    = $08
ACT_FIRE     = $10

zp_src = $fb
zp_dst = $fd

start:
    sei
    lda $d020
    sta old_border
    lda $d021
    sta old_background
    lda $d015
    sta old_enable
    lda $d010
    sta old_x_msb
    lda $d01c
    sta old_multicolor
    lda $d01d
    sta old_expand_x
    lda $d017
    sta old_expand_y
    lda $d01b
    sta old_priority
    ldx #11
@save_positions:
    lda VIC,x
    sta old_positions,x
    dex
    bpl @save_positions
    ldx #5
@save_slots:
    lda SPR_PTR,x
    sta old_pointers,x
    lda $d027,x
    sta old_colors,x
    dex
    bpl @save_slots
    ldx #3
@save_zp:
    lda zp_src,x
    sta old_zp,x
    dex
    bpl @save_zp

    lda #0
    sta $d020
    sta $d021
    sta $d01c
    sta $d01d
    sta $d017
    sta $d01b
    jsr copy_sprites
    jsr configure_sprites
    jsr draw_arena
    jsr reset_world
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
    jsr update_player
    jsr update_one_enemy
    jsr check_contacts
    jsr render_all
    jsr render_hud
    jsr STOP
    bne main

quit:
    sei
    lda old_enable
    sta $d015
    lda old_x_msb
    sta $d010
    lda old_multicolor
    sta $d01c
    lda old_expand_x
    sta $d01d
    lda old_expand_y
    sta $d017
    lda old_priority
    sta $d01b
    ldx #11
@restore_positions:
    lda old_positions,x
    sta VIC,x
    dex
    bpl @restore_positions
    ldx #5
@restore_slots:
    lda old_pointers,x
    sta SPR_PTR,x
    lda old_colors,x
    sta $d027,x
    dex
    bpl @restore_slots
    lda old_border
    sta $d020
    lda old_background
    sta $d021
    ldx #3
@restore_zp:
    lda old_zp,x
    sta zp_src,x
    dex
    bpl @restore_zp
    cli
    lda #147
    jsr CHROUT
    rts

wait_frame:
@leave:
    lda $d012
    cmp #FRAME_LINE
    beq @leave
@enter:
    lda $d012
    cmp #FRAME_LINE
    bne @enter
    rts

snapshot_input:
    lda JOY2
    eor #$ff
    and #%00011111
    sta input_now
    eor input_prev
    and input_now
    sta input_pressed
    lda input_now
    sta input_prev
    lda player_iframes
    beq @cooldown
    dec player_iframes
@cooldown:
    lda move_cooldown
    beq @done
    dec move_cooldown
@done:
    rts

update_player:
    lda input_pressed
    and #ACT_FIRE
    beq @movement
    jsr stun_pulse
@movement:
    lda move_cooldown
    beq @ready
    rts
@ready:
    lda #0
    sta step_x
    sta step_y
    lda input_now
    and #ACT_UP
    beq @down
    lda #$ff
    sta step_y
    bne @attempt
@down:
    lda input_now
    and #ACT_DOWN
    beq @left
    lda #1
    sta step_y
    bne @attempt
@left:
    lda input_now
    and #ACT_LEFT
    beq @right
    lda #$ff
    sta step_x
    bne @attempt
@right:
    lda input_now
    and #ACT_RIGHT
    beq @done
    lda #1
    sta step_x
@attempt:
    lda #4
    sta move_cooldown
    lda player_x
    clc
    adc step_x
    sta test_x
    lda player_y
    clc
    adc step_y
    sta test_y
    jsr is_solid
    bcs @done
    lda test_x
    sta player_x
    lda test_y
    sta player_y
@done:
    rts

stun_pulse:
    ldx #0
@loop:
    stx actor_index
    jsr distance_to_player
    lda distance_sum
    cmp #5
    bcs @next
    ldx actor_index
    lda player_x
    sta last_x,x
    lda player_y
    sta last_y,x
    lda #STATE_STUNNED
    jsr enter_state
@next:
    ldx actor_index
    inx
    cpx #ENEMY_COUNT
    bne @loop
    rts

update_one_enemy:
    ldx ai_cursor
    stx actor_index
    lda enemy_state,x
    cmp #STATE_STUNNED
    bne @active
    jsr tick_state_timer
    ldx actor_index
    lda state_timer,x
    bne @advance
    lda #STATE_SEARCH
    jsr enter_state
    jmp @advance
@active:
    jsr tick_state_timer
    ldx actor_index
    jsr sense_player
    ldx actor_index
    jsr decide_state
    ldx actor_index
    jsr run_state
@advance:
    inc ai_cursor
    lda ai_cursor
    cmp #ENEMY_COUNT
    bcc @done
    lda #0
    sta ai_cursor
@done:
    rts

tick_state_timer:
    lda state_timer,x
    beq @done
    dec state_timer,x
@done:
    rts

sense_player:
    lda #0
    sta sense_flags
    jsr distance_to_player
    ldx actor_index
    lda enemy_kind,x
    tay
    lda distance_sum
    cmp kind_hearing,y
    bcs @sight
    lda sense_flags
    ora #SENSE_HEARD
    sta sense_flags
@sight:
    ldx actor_index
    lda enemy_x,x
    cmp player_x
    bne @horizontal
    lda dist_y
    ldx actor_index
    ldy enemy_kind,x
    cmp kind_sight,y
    bcs @done
    jsr clear_vertical
    bcs @done
    jmp @seen
@horizontal:
    ldx actor_index
    lda enemy_y,x
    cmp player_y
    bne @done
    lda dist_x
    ldy enemy_kind,x
    cmp kind_sight,y
    bcs @done
    jsr clear_horizontal
    bcs @done
@seen:
    lda sense_flags
    ora #SENSE_SEEN
    sta sense_flags
@done:
    ldx actor_index
    rts

distance_to_player:
    lda player_x
    sec
    sbc enemy_x,x
    bcs @x_positive
    eor #$ff
    clc
    adc #1
@x_positive:
    sta dist_x
    lda player_y
    sec
    sbc enemy_y,x
    bcs @y_positive
    eor #$ff
    clc
    adc #1
@y_positive:
    sta dist_y
    clc
    adc dist_x
    sta distance_sum
    rts

clear_horizontal:
    ldx actor_index
    lda enemy_x,x
    cmp player_x
    bcc @right
    lda #$ff
    bne @step_ready
@right:
    lda #1
@step_ready:
    sta ray_step
    clc
    adc enemy_x,x
    sta ray_pos
@loop:
    lda ray_pos
    cmp player_x
    beq @clear
    sta test_x
    lda player_y
    sta test_y
    jsr is_solid
    bcs @blocked
    lda ray_pos
    clc
    adc ray_step
    sta ray_pos
    jmp @loop
@clear:
    clc
    rts
@blocked:
    sec
    rts

clear_vertical:
    ldx actor_index
    lda enemy_y,x
    cmp player_y
    bcc @down
    lda #$ff
    bne @step_ready
@down:
    lda #1
@step_ready:
    sta ray_step
    clc
    adc enemy_y,x
    sta ray_pos
@loop:
    lda ray_pos
    cmp player_y
    beq @clear
    sta test_y
    lda player_x
    sta test_x
    jsr is_solid
    bcs @blocked
    lda ray_pos
    clc
    adc ray_step
    sta ray_pos
    jmp @loop
@clear:
    clc
    rts
@blocked:
    sec
    rts

decide_state:
    lda sense_flags
    and #SENSE_SEEN
    beq @heard
    lda player_x
    sta last_x,x
    lda player_y
    sta last_y,x
    lda #STATE_CHASE
    jsr enter_state
    rts
@heard:
    lda sense_flags
    and #SENSE_HEARD
    beq @lost
    lda player_x
    sta last_x,x
    lda player_y
    sta last_y,x
    lda enemy_state,x
    cmp #STATE_CHASE
    beq @done
    lda #STATE_ALERT
    jsr enter_state
    rts
@lost:
    lda enemy_state,x
    cmp #STATE_CHASE
    bne @alert_timeout
    lda #STATE_SEARCH
    jsr enter_state
    rts
@alert_timeout:
    cmp #STATE_ALERT
    bne @search_timeout
    lda state_timer,x
    bne @done
    lda #STATE_SEARCH
    jsr enter_state
    rts
@search_timeout:
    cmp #STATE_SEARCH
    bne @done
    lda state_timer,x
    bne @done
    lda #STATE_PATROL
    jsr enter_state
@done:
    rts

enter_state:
    cmp enemy_state,x
    beq @done
    sta enemy_state,x
    tay
    lda state_duration,y
    sta state_timer,x
@done:
    rts

run_state:
    lda enemy_state,x
    beq state_patrol
    cmp #STATE_ALERT
    beq state_alert
    cmp #STATE_CHASE
    beq state_chase
    cmp #STATE_SEARCH
    beq state_search
    rts

state_patrol:
    lda enemy_kind,x
    cmp #KIND_SENTRY
    beq @done
    cmp #KIND_WANDER
    beq @wander
    lda enemy_dir,x
    jsr move_by_direction
    bcc @done
    ldx actor_index
    inc enemy_dir,x
    lda enemy_dir,x
    and #3
    sta enemy_dir,x
    rts
@wander:
    jsr next_random
    and #3
    jsr move_by_direction
@done:
    rts

state_alert:
    lda last_x,x
    sta goal_x
    lda last_y,x
    sta goal_y
    jsr move_toward_goal
    rts

state_chase:
    lda player_x
    sta goal_x
    lda player_y
    sta goal_y
    jsr move_toward_goal
    rts

state_search:
    lda last_x,x
    sta goal_x
    lda last_y,x
    sta goal_y
    cmp enemy_y,x
    bne @move
    lda goal_x
    cmp enemy_x,x
    bne @move
    lda #STATE_PATROL
    jsr enter_state
    rts
@move:
    jsr move_toward_goal
    rts

move_toward_goal:
    stx actor_index
    lda goal_x
    cmp enemy_x,x
    beq @vertical
    bcc @left
    lda #3
    bne @try_x
@left:
    lda #2
@try_x:
    jsr move_by_direction
    bcc @done
@vertical:
    ldx actor_index
    lda goal_y
    cmp enemy_y,x
    beq @done
    bcc @up
    lda #1
    bne @try_y
@up:
    lda #0
@try_y:
    jsr move_by_direction
@done:
    ldx actor_index
    rts

move_by_direction:
    tay
    lda direction_dx,y
    sta step_x
    lda direction_dy,y
    sta step_y
    jsr try_enemy_move
    rts

try_enemy_move:
    stx actor_index
    lda enemy_x,x
    clc
    adc step_x
    sta target_x
    sta test_x
    lda enemy_y,x
    clc
    adc step_y
    sta target_y
    sta test_y
    jsr is_solid
    bcs @blocked
    ldy #0
@occupancy:
    cpy actor_index
    beq @next
    lda enemy_x,y
    cmp target_x
    bne @next
    lda enemy_y,y
    cmp target_y
    beq @blocked
@next:
    iny
    cpy #ENEMY_COUNT
    bne @occupancy
    ldx actor_index
    lda target_x
    sta enemy_x,x
    lda target_y
    sta enemy_y,x
    clc
    rts
@blocked:
    ldx actor_index
    sec
    rts

is_solid:
    lda test_x
    cmp #1
    bcc @solid
    cmp #39
    bcs @solid
    lda test_y
    cmp #3
    bcc @solid
    cmp #23
    bcs @solid
    lda test_x
    cmp #20
    bne @horizontal
    lda test_y
    cmp #7
    bcc @horizontal
    cmp #19
    bcs @horizontal
    cmp #12
    beq @clear
    bne @solid
@horizontal:
    lda test_y
    cmp #13
    bne @clear
    lda test_x
    cmp #8
    bcc @clear
    cmp #15
    bcc @solid
@clear:
    clc
    rts
@solid:
    sec
    rts

check_contacts:
    lda player_iframes
    bne @done
    ldx #0
@loop:
    lda enemy_x,x
    cmp player_x
    bne @next
    lda enemy_y,x
    cmp player_y
    beq @hit
@next:
    inx
    cpx #ENEMY_COUNT
    bne @loop
@done:
    rts
@hit:
    lda #50
    sta player_iframes
    dec player_health
    bne @reset_player
    jsr reset_world
    rts
@reset_player:
    lda #2
    sta player_x
    lda #4
    sta player_y
    rts

next_random:
    lda rng_state
    lsr
    bcc @store
    eor #$b8
@store:
    sta rng_state
    rts

reset_world:
    lda #2
    sta player_x
    lda #4
    sta player_y
    lda #3
    sta player_health
    lda #0
    sta player_iframes
    sta move_cooldown
    sta ai_cursor
    sta input_prev
    ldx #0
@enemies:
    lda enemy_start_x,x
    sta enemy_x,x
    sta home_x,x
    sta last_x,x
    lda enemy_start_y,x
    sta enemy_y,x
    sta home_y,x
    sta last_y,x
    lda enemy_start_kind,x
    sta enemy_kind,x
    lda enemy_start_dir,x
    sta enemy_dir,x
    lda #STATE_PATROL
    sta enemy_state,x
    lda #0
    sta state_timer,x
    inx
    cpx #ENEMY_COUNT
    bne @enemies
    lda #$a7
    sta rng_state
    rts

configure_sprites:
    lda #$c0
    sta SPR_PTR
    ldx #1
@enemy_pointers:
    lda #$c1
    sta SPR_PTR,x
    inx
    cpx #SPRITE_COUNT
    bne @enemy_pointers
    lda #1
    sta $d027
    lda #2
    sta $d028
    lda #5
    sta $d029
    lda #7
    sta $d02a
    lda #8
    sta $d02b
    lda #10
    sta $d02c
    lda #%00111111
    sta $d015
    rts

copy_sprites:
    ldx #0
@loop:
    lda sprite_source,x
    sta SPR_DATA,x
    lda sprite_source+64,x
    sta SPR_DATA+64,x
    inx
    cpx #64
    bne @loop
    rts

render_all:
    ldx #PLAYER_SLOT
    lda player_x
    ldy player_y
    jsr publish_actor
    ldx #0
@enemies:
    stx actor_index
    lda enemy_x,x
    ldy enemy_y,x
    inx
    jsr publish_actor
    ldx actor_index
    inx
    cpx #ENEMY_COUNT
    bne @enemies
    rts

publish_actor:
    sta logical_x
    sty logical_y
    stx sprite_slot
    lda #0
    sta pixel_msb
    lda logical_x
    asl
    rol pixel_msb
    asl
    rol pixel_msb
    asl
    rol pixel_msb
    clc
    adc #24
    bcc @x_ready
    inc pixel_msb
@x_ready:
    sta pixel_x
    tya
    asl
    asl
    asl
    clc
    adc #42
    sta pixel_y
    ldx sprite_slot
    ldy sprite_offsets,x
    lda pixel_x
    sta VIC,y
    lda pixel_y
    sta VIC+1,y
    lda $d010
    and sprite_clear_bits,x
    sta $d010
    lda pixel_msb
    beq @done
    lda $d010
    ora sprite_set_bits,x
    sta $d010
@done:
    lda #0
    sta pixel_msb
    rts

draw_arena:
    lda #0
    sta draw_y
@row:
    ldx draw_y
    lda screen_row_lo,x
    sta zp_dst
    lda screen_row_hi,x
    sta zp_dst+1
    lda color_row_lo,x
    sta zp_src
    lda color_row_hi,x
    sta zp_src+1
    lda #0
    sta draw_x
@column:
    lda draw_x
    sta test_x
    lda draw_y
    sta test_y
    cmp #2
    bcc @blank
    cmp #24
    bcs @blank
    jsr is_solid
    bcc @blank
    lda #160
    bne @store
@blank:
    lda #32
@store:
    ldy draw_x
    sta (zp_dst),y
    lda #1
    sta (zp_src),y
    inc draw_x
    lda draw_x
    cmp #40
    bne @column
    inc draw_y
    lda draw_y
    cmp #25
    beq @rows_done
    jmp @row
@rows_done:
    ldx #39
@hud:
    lda hud_text,x
    sta SCREEN,x
    lda #1
    sta COLOR,x
    dex
    bpl @hud
    rts

render_hud:
    lda player_health
    clc
    adc #48
    sta SCREEN+15
    ldx #0
@states:
    lda enemy_state,x
    clc
    adc #48
    sta SCREEN+33,x
    inx
    cpx #ENEMY_COUNT
    bne @states
    lda player_iframes
    beq @normal
    lda #2
    bne @border
@normal:
    lda #0
@border:
    sta $d020
    rts

direction_dx:
!byte 0,0,$ff,1
direction_dy:
!byte $ff,1,0,0
state_duration:
!byte 0,18,0,28,12
kind_hearing:
!byte 8,5,7
kind_sight:
!byte 9,12,7

sprite_offsets:
!byte 0,2,4,6,8,10
sprite_set_bits:
!byte 1,2,4,8,16,32
sprite_clear_bits:
!byte $fe,$fd,$fb,$f7,$ef,$df

enemy_start_x:
!byte 6,33,7,32,25
enemy_start_y:
!byte 6,6,19,19,10
enemy_start_kind:
!byte 0,1,2,0,2
enemy_start_dir:
!byte 0,1,2,3,0

screen_row_lo:
!for row,0,24 { !byte <(SCREEN+row*40) }
screen_row_hi:
!for row,0,24 { !byte >(SCREEN+row*40) }
color_row_lo:
!for row,0,24 { !byte <(COLOR+row*40) }
color_row_hi:
!for row,0,24 { !byte >(COLOR+row*40) }

hud_text:
!scr "state hunt  hp:0  fire=stun ai:00000    "

tick:           !byte 0
test_joy:       !byte $ff
!ifdef TEST {
script:
    !fill 36, $ff           ; stand still at (2,4): the guard hears and comes
    !fill 2, $ef            ; fire: stun pulse when it is close
    !fill 60, $fd           ; walk down ...
    !fill 60, $f7           ; ... and right
    !fill 98, $ff
}
player_x:       !byte 0
player_y:       !byte 0
player_health:  !byte 0
player_iframes: !byte 0
move_cooldown:  !byte 0
input_now:      !byte 0
input_prev:     !byte 0
input_pressed:  !byte 0
ai_cursor:      !byte 0
rng_state:      !byte 0
sense_flags:    !byte 0
actor_index:    !byte 0

enemy_x:       !fill ENEMY_COUNT,0
enemy_y:       !fill ENEMY_COUNT,0
enemy_kind:    !fill ENEMY_COUNT,0
enemy_state:   !fill ENEMY_COUNT,0
state_timer:   !fill ENEMY_COUNT,0
enemy_dir:     !fill ENEMY_COUNT,0
home_x:        !fill ENEMY_COUNT,0
home_y:        !fill ENEMY_COUNT,0
last_x:        !fill ENEMY_COUNT,0
last_y:        !fill ENEMY_COUNT,0

step_x:        !byte 0
step_y:        !byte 0
test_x:        !byte 0
test_y:        !byte 0
target_x:      !byte 0
target_y:      !byte 0
goal_x:        !byte 0
goal_y:        !byte 0
dist_x:        !byte 0
dist_y:        !byte 0
distance_sum:  !byte 0
ray_step:      !byte 0
ray_pos:       !byte 0
logical_x:     !byte 0
logical_y:     !byte 0
pixel_x:       !byte 0
pixel_y:       !byte 0
pixel_msb:     !byte 0
sprite_slot:   !byte 0
draw_x:        !byte 0
draw_y:        !byte 0

old_border:      !byte 0
old_background:  !byte 0
old_enable:      !byte 0
old_x_msb:       !byte 0
old_multicolor:  !byte 0
old_expand_x:    !byte 0
old_expand_y:    !byte 0
old_priority:    !byte 0
old_positions:   !fill 12,0
old_pointers:    !fill 6,0
old_colors:      !fill 6,0
old_zp:          !fill 4,0

sprite_source:
!byte %00011000,%00000000,%00111100
!byte %00000000,%01111110,%00000000
!byte %11011011,%00000001,%11111111
!byte %10000001,%11111111,%11111111
!byte %11111111,%11111111,%01111110
!byte %00000000,%00111100,%00000000
!byte %01100110,%00000000,%11000011
!fill 43,0
!byte %00011000,%00000000,%00111100
!byte %00000000,%01111110,%00000000
!byte %11111111,%00000001,%10111101
!byte %10000001,%11111111,%11111111
!byte %10100101,%11111111,%01111110
!byte %00000000,%00100100,%00000000
!byte %01000010,%00000000,%10000001
!fill 43,0
