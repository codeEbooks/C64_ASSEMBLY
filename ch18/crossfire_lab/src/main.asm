!cpu 6510
!to "build/crossfire_lab.prg", cbm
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
CHROUT       = $ffd2
STOP         = $ffe1
FRAME_LINE   = 250

DRONE_COUNT  = 3
PROJ_COUNT   = 4
SPRITE_COUNT = 8

FACTION_PLAYER = 0
FACTION_ENEMY  = 1
TARGET_PLAYER  = 0
TARGET_DRONE   = 1

ACT_UP       = $01
ACT_DOWN     = $02
ACT_LEFT     = $04
ACT_RIGHT    = $08
ACT_FIRE     = $10

DIR_UP       = 0
DIR_DOWN     = 1
DIR_LEFT     = 2
DIR_RIGHT    = 3

zp_src       = $fb
zp_dst       = $fd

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
    ldx #15
save_positions:
    lda VIC,x
    sta old_positions,x
    dex
    bpl save_positions
    ldx #7
save_slots:
    lda SPR_PTR,x
    sta old_pointers,x
    lda $d027,x
    sta old_colors,x
    dex
    bpl save_slots
    ldx #3
save_zero_page:
    lda zp_src,x
    sta old_zp,x
    dex
    bpl save_zero_page

    lda #0
    sta $d020
    sta $d021
    sta $d01c
    sta $d01d
    sta $d017
    sta $d01b
    jsr draw_arena
    jsr configure_sprites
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
    jsr update_timers
    jsr update_player
    jsr update_enemy_weapon
    jsr update_one_projectile
    jsr apply_hit_event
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
    ldx #15
restore_positions:
    lda old_positions,x
    sta VIC,x
    dex
    bpl restore_positions
    ldx #7
restore_slots:
    lda old_pointers,x
    sta SPR_PTR,x
    lda old_colors,x
    sta $d027,x
    dex
    bpl restore_slots
    lda old_border
    sta $d020
    lda old_background
    sta $d021
    ldx #3
restore_zero_page:
    lda old_zp,x
    sta zp_src,x
    dex
    bpl restore_zero_page
    cli
    lda #147
    jsr CHROUT
    rts

wait_frame:
wait_leave:
    lda $d012
    cmp #FRAME_LINE
    beq wait_leave
wait_enter:
    lda $d012
    cmp #FRAME_LINE
    bne wait_enter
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
    rts

update_timers:
    lda player_cooldown
    beq timer_move
    dec player_cooldown
timer_move:
    lda move_cooldown
    beq timer_iframes
    dec move_cooldown
timer_iframes:
    lda player_iframes
    beq timer_enemy_fire
    dec player_iframes
timer_enemy_fire:
    lda enemy_fire_timer
    beq timer_drone_flash
    dec enemy_fire_timer
timer_drone_flash:
    ldx #DRONE_COUNT
timer_flash_loop:
    dex
    lda drone_iframes,x
    beq timer_flash_next
    dec drone_iframes,x
timer_flash_next:
    cpx #0                  ; Z from X, not from the last load (first-edition bug)
    bne timer_flash_loop
    inc energy_clock
    lda energy_clock
    cmp #24
    bcc timers_done
    lda #0
    sta energy_clock
    lda player_energy
    cmp #9
    bcs timers_done
    inc player_energy
timers_done:
    rts

update_player:
    lda input_pressed
    and #ACT_FIRE
    beq player_movement
    jsr request_player_fire
player_movement:
    lda move_cooldown
    beq player_ready
    rts
player_ready:
    lda input_now
    and #ACT_UP
    beq player_down
    lda #DIR_UP
    sta player_facing
    lda #0
    sta move_dx
    lda #$ff
    sta move_dy
    jmp try_player_move
player_down:
    lda input_now
    and #ACT_DOWN
    beq player_left
    lda #DIR_DOWN
    sta player_facing
    lda #0
    sta move_dx
    lda #1
    sta move_dy
    jmp try_player_move
player_left:
    lda input_now
    and #ACT_LEFT
    beq player_right
    lda #DIR_LEFT
    sta player_facing
    lda #$ff
    sta move_dx
    lda #0
    sta move_dy
    jmp try_player_move
player_right:
    lda input_now
    and #ACT_RIGHT
    beq player_done
    lda #DIR_RIGHT
    sta player_facing
    lda #1
    sta move_dx
    lda #0
    sta move_dy
    jmp try_player_move
player_done:
    rts

try_player_move:
    lda player_x
    clc
    adc move_dx
    sta candidate_x
    lda player_y
    clc
    adc move_dy
    sta candidate_y
    jsr is_candidate_solid
    bcs player_move_done
    lda candidate_x
    sta player_x
    lda candidate_y
    sta player_y
    lda #3
    sta move_cooldown
player_move_done:
    rts

request_player_fire:
    lda player_cooldown
    bne player_fire_fail
    lda player_energy
    beq player_fire_fail
    lda player_x
    sta spawn_x
    lda player_y
    sta spawn_y
    lda player_facing
    jsr direction_to_delta
    lda spawn_x
    clc
    adc spawn_dx
    sta spawn_x
    lda spawn_y
    clc
    adc spawn_dy
    sta spawn_y
    lda #FACTION_PLAYER
    sta spawn_faction
    lda #1
    sta spawn_damage
    lda #28
    sta spawn_ttl
    jsr advance_spawn_cell
    jsr allocate_projectile
    bcc player_fire_fail
    dec player_energy
    lda #8
    sta player_cooldown
player_fire_fail:
    rts

update_enemy_weapon:
    lda enemy_fire_timer
    beq enemy_fire_ready
    rts
enemy_fire_ready:
    lda #45
    sta enemy_fire_timer
    ldx enemy_fire_cursor
    inx
    cpx #DRONE_COUNT
    bcc enemy_cursor_ok
    ldx #0
enemy_cursor_ok:
    stx enemy_fire_cursor
    lda drone_health,x
    bne enemy_live
    rts
enemy_live:
    lda drone_x,x
    sta spawn_x
    lda drone_y,x
    sta spawn_y
    jsr aim_enemy_cardinal
    lda spawn_x
    clc
    adc spawn_dx
    sta spawn_x
    lda spawn_y
    clc
    adc spawn_dy
    sta spawn_y
    lda #FACTION_ENEMY
    sta spawn_faction
    lda #1
    sta spawn_damage
    lda #34
    sta spawn_ttl
    jsr advance_spawn_cell
    jsr allocate_projectile
    rts

aim_enemy_cardinal:
    lda player_x
    sec
    sbc spawn_x
    jsr absolute_a
    sta distance_x
    lda player_y
    sec
    sbc spawn_y
    jsr absolute_a
    sta distance_y
    lda distance_x
    cmp distance_y
    bcc aim_vertical
    lda player_x
    cmp spawn_x
    bcc aim_left
    lda #DIR_RIGHT
    jmp direction_to_delta
aim_left:
    lda #DIR_LEFT
    jmp direction_to_delta
aim_vertical:
    lda player_y
    cmp spawn_y
    bcc aim_up
    lda #DIR_DOWN
    jmp direction_to_delta
aim_up:
    lda #DIR_UP
    jmp direction_to_delta

absolute_a:
    bpl absolute_done
    eor #$ff
    clc
    adc #1
absolute_done:
    rts

direction_to_delta:
    tax
    lda direction_dx,x
    sta spawn_dx
    lda direction_dy,x
    sta spawn_dy
    rts

advance_spawn_cell:
    lda spawn_x
    sta candidate_x
    lda spawn_y
    sta candidate_y
    jsr is_candidate_solid
    bcc spawn_cell_clear
    lda #0
    sta spawn_ttl
spawn_cell_clear:
    rts

allocate_projectile:
    lda spawn_ttl
    beq allocation_fail
    ldx #0
allocation_scan:
    lda proj_active,x
    beq allocation_found
    inx
    cpx #PROJ_COUNT
    bcc allocation_scan
allocation_fail:
    clc
    rts
allocation_found:
    lda spawn_x
    sta proj_x,x
    lda spawn_y
    sta proj_y,x
    lda spawn_dx
    sta proj_dx,x
    lda spawn_dy
    sta proj_dy,x
    lda spawn_faction
    sta proj_faction,x
    lda spawn_damage
    sta proj_damage,x
    lda spawn_ttl
    sta proj_ttl,x
    lda #1
    sta proj_active,x
    sec
    rts

update_one_projectile:
    ldx projectile_cursor
    inx
    cpx #PROJ_COUNT
    bcc projectile_cursor_ok
    ldx #0
projectile_cursor_ok:
    stx projectile_cursor
    lda proj_active,x
    bne projectile_live
    rts
projectile_live:
    lda proj_ttl,x
    beq projectile_expire
    dec proj_ttl,x
    beq projectile_expire
    lda proj_x,x
    clc
    adc proj_dx,x
    sta candidate_x
    lda proj_y,x
    clc
    adc proj_dy,x
    sta candidate_y
    jsr is_candidate_solid
    bcs projectile_expire
    jsr detect_projectile_hit
    bcs projectile_expire
    lda candidate_x
    sta proj_x,x
    lda candidate_y
    sta proj_y,x
    rts
projectile_expire:
    lda #0
    sta proj_active,x
    rts

detect_projectile_hit:
    lda hit_pending
    beq hit_mailbox_free
    jmp projectile_no_hit
hit_mailbox_free:
    lda proj_faction,x
    cmp #FACTION_PLAYER
    beq test_drones
test_player:
    lda candidate_x
    cmp player_x
    bne projectile_no_hit
    lda candidate_y
    cmp player_y
    bne projectile_no_hit
    lda #TARGET_PLAYER
    sta hit_kind
    lda #0
    sta hit_index
    jmp publish_hit
test_drones:
    ldy #0
test_drone_loop:
    lda drone_health,y
    beq test_drone_next
    lda candidate_x
    cmp drone_x,y
    bne test_drone_next
    lda candidate_y
    cmp drone_y,y
    bne test_drone_next
    lda #TARGET_DRONE
    sta hit_kind
    sty hit_index
publish_hit:
    lda proj_damage,x
    sta hit_damage
    lda proj_faction,x
    sta hit_faction
    lda #1
    sta hit_pending
    sec
    rts
test_drone_next:
    iny
    cpy #DRONE_COUNT
    bcc test_drone_loop
projectile_no_hit:
    clc
    rts

apply_hit_event:
    lda hit_pending
    bne hit_ready
    rts
hit_ready:
    lda #0
    sta hit_pending
    lda hit_kind
    cmp #TARGET_PLAYER
    beq damage_player
damage_drone:
    ldx hit_index
    lda drone_iframes,x
    bne damage_done
    lda drone_health,x
    sec
    sbc hit_damage
    bcs store_drone_health
    lda #0
store_drone_health:
    sta drone_health,x
    lda #6
    sta drone_iframes,x
    lda drone_health,x
    bne damage_done
    lda score_bcd
    clc
    adc #1
    sta score_bcd
    jmp damage_done
damage_player:
    lda player_iframes
    bne damage_done
    lda player_health
    sec
    sbc hit_damage
    bcs store_player_health
    lda #0
store_player_health:
    sta player_health
    lda #35
    sta player_iframes
    lda player_health
    bne damage_done
    jsr respawn_player
damage_done:
    rts

respawn_player:
    lda #5
    sta player_health
    lda #6
    sta player_x
    lda #13
    sta player_y
    lda #90
    sta player_iframes
    ldx #PROJ_COUNT
respawn_clear_projectiles:
    dex
    lda #0
    sta proj_active,x
    cpx #0                  ; Z from X, not from the last load (first-edition bug)
    bne respawn_clear_projectiles
    rts

is_candidate_solid:
    lda candidate_x
    cmp #1
    bcc candidate_solid
    cmp #39
    bcs candidate_solid
    lda candidate_y
    cmp #4
    bcc candidate_solid
    cmp #23
    bcs candidate_solid
    lda candidate_x
    cmp #20
    bne candidate_clear
    lda candidate_y
    cmp #7
    bcc candidate_clear
    cmp #20
    bcs candidate_clear
    cmp #13
    beq candidate_clear
candidate_solid:
    sec
    rts
candidate_clear:
    clc
    rts

configure_sprites:
    lda #$c0
    sta SPR_PTR
    lda #$c1
    sta SPR_PTR+1
    sta SPR_PTR+2
    sta SPR_PTR+3
    lda #$c2
    sta SPR_PTR+4
    sta SPR_PTR+5
    sta SPR_PTR+6
    sta SPR_PTR+7
    lda #5
    sta $d027
    lda #10
    sta $d028
    sta $d029
    sta $d02a
    lda #1
    sta $d02b
    sta $d02c
    sta $d02d
    sta $d02e
    rts

reset_world:
    lda #0
    sta input_now
    sta input_prev
    sta input_pressed
    sta player_cooldown
    sta move_cooldown
    sta player_iframes
    sta enemy_fire_timer
    sta enemy_fire_cursor
    sta projectile_cursor
    sta energy_clock
    sta score_bcd
    sta hit_pending
    lda #6
    sta player_x
    lda #13
    sta player_y
    lda #DIR_RIGHT
    sta player_facing
    lda #5
    sta player_health
    lda #9
    sta player_energy
    ldx #DRONE_COUNT
reset_drones:
    dex
    lda drone_start_x,x
    sta drone_x,x
    lda drone_start_y,x
    sta drone_y,x
    lda #3
    sta drone_health,x
    lda #0
    sta drone_iframes,x
    cpx #0                  ; Z from X, not from the last load (first-edition bug)
    bne reset_drones
    ldx #PROJ_COUNT
reset_projectiles:
    dex
    lda #0
    sta proj_active,x
    sta proj_x,x
    sta proj_y,x
    sta proj_dx,x
    sta proj_dy,x
    sta proj_faction,x
    sta proj_damage,x
    sta proj_ttl,x
    cpx #0                  ; Z from X, not from the last load (first-edition bug)
    bne reset_projectiles
    rts

render_all:
    lda player_x
    sta render_x
    lda player_y
    sta render_y
    lda #1
    sta render_mask
    ldx #DRONE_COUNT
render_copy_drones:
    dex
    lda drone_x,x
    sta render_x+1,x
    lda drone_y,x
    sta render_y+1,x
    lda drone_health,x
    beq render_drone_next
    lda render_mask
    ora drone_sprite_bit,x
    sta render_mask
render_drone_next:
    cpx #0                  ; Z from X, not from the last load (first-edition bug)
    bne render_copy_drones
    ldx #PROJ_COUNT
render_copy_projectiles:
    dex
    lda proj_x,x
    sta render_x+4,x
    lda proj_y,x
    sta render_y+4,x
    lda proj_active,x
    beq render_projectile_next
    lda render_mask
    ora projectile_sprite_bit,x
    sta render_mask
render_projectile_next:
    cpx #0                  ; Z from X, not from the last load (first-edition bug)
    bne render_copy_projectiles
    lda #0
    sta $d010
    sta render_slot
render_slot_loop:
    ldx render_slot
    lda render_x,x
    sta render_low
    lda #0
    sta render_high
    asl render_low
    rol render_high
    asl render_low
    rol render_high
    asl render_low
    rol render_high
    lda render_low
    clc
    adc #24
    sta render_low
    bcc render_x_ready
    inc render_high
render_x_ready:
    ldx render_slot
    ldy sprite_offset,x
    lda render_low
    sta VIC,y
    lda render_high
    beq render_y_value
    lda $d010
    ora sprite_bit,x
    sta $d010
render_y_value:
    ldx render_slot
    lda render_y,x
    asl
    asl
    asl
    clc
    adc #50
    ldy sprite_offset,x
    iny
    sta VIC,y
    inc render_slot
    lda render_slot
    cmp #SPRITE_COUNT
    bcs render_slots_done
    jmp render_slot_loop
render_slots_done:
    lda render_mask
    sta $d015
    rts

render_hud:
    lda player_health
    ora #$30
    sta SCREEN+13
    lda player_energy
    ora #$30
    sta SCREEN+18
    lda score_bcd
    lsr
    lsr
    lsr
    lsr
    ora #$30
    sta SCREEN+23
    lda score_bcd
    and #$0f
    ora #$30
    sta SCREEN+24
    ldx #DRONE_COUNT
render_drone_health:
    dex
    lda drone_health,x
    ora #$30
    sta SCREEN+29,x
    cpx #0                  ; Z from X, not from the last load (first-edition bug)
    bne render_drone_health
    rts

draw_arena:
    lda #<SCREEN
    sta zp_dst
    lda #>SCREEN
    sta zp_dst+1
    ldx #4
draw_page:
    ldy #0
    lda #32
draw_fill:
    sta (zp_dst),y
    iny
    bne draw_fill
    inc zp_dst+1
    dex
    bne draw_page
    lda #<COLOR
    sta zp_dst
    lda #>COLOR
    sta zp_dst+1
    ldx #4
draw_color_page:
    ldy #0
    lda #12
draw_color_fill:
    sta (zp_dst),y
    iny
    bne draw_color_fill
    inc zp_dst+1
    dex
    bne draw_color_page
    ldx #39
    lda #35
draw_horizontal:
    sta SCREEN+120,x
    sta SCREEN+920,x
    dex
    bpl draw_horizontal
    lda #<(SCREEN+160)
    sta zp_dst
    lda #>(SCREEN+160)
    sta zp_dst+1
    ldx #19
draw_side_loop:
    ldy #0
    lda #35
    sta (zp_dst),y
    ldy #39
    sta (zp_dst),y
    lda zp_dst
    clc
    adc #40
    sta zp_dst
    bcc draw_side_next
    inc zp_dst+1
draw_side_next:
    dex
    bne draw_side_loop
    lda #<(SCREEN+280)
    sta zp_dst
    lda #>(SCREEN+280)
    sta zp_dst+1
    ldx #13
draw_wall_loop:
    cpx #7
    beq draw_wall_gap
    ldy #20
    lda #42
    sta (zp_dst),y
draw_wall_gap:
    lda zp_dst
    clc
    adc #40
    sta zp_dst
    bcc draw_wall_next
    inc zp_dst+1
draw_wall_next:
    dex
    bne draw_wall_loop
    ldx #39
draw_hud_text:
    lda hud_text,x
    sta SCREEN,x
    dex
    bpl draw_hud_text
    rts

direction_dx: !byte 0,0,$ff,1
direction_dy: !byte $ff,1,0,0
drone_start_x: !byte 33,33,33
drone_start_y: !byte 6,13,20
drone_sprite_bit: !byte %00000010,%00000100,%00001000
projectile_sprite_bit: !byte $10,$20,$40,$80
sprite_bit: !byte 1,2,4,8,16,32,64,128
sprite_offset: !byte 0,2,4,6,8,10,12,14
hud_text:
!scr "crossfire hp:0 en:0 sc:00 dr:000 stop   "

tick: !byte 0
test_joy: !byte $ff
!ifdef TEST {
FIRE = $ef
script:                     ; facing right, on the middle drone's row
    !for k, 1, 8 { !byte FIRE, FIRE
                   !fill 10, $ff }
    !fill 6, $fe            ; up ...
    !fill 30, $fe
    !for k, 1, 6 { !byte FIRE, FIRE
                   !fill 10, $ff }
    !fill 32, $ff
}
input_now: !byte 0
input_prev: !byte 0
input_pressed: !byte 0
player_x: !byte 0
player_y: !byte 0
player_facing: !byte 0
player_health: !byte 0
player_energy: !byte 0
player_cooldown: !byte 0
player_iframes: !byte 0
move_cooldown: !byte 0
move_dx: !byte 0
move_dy: !byte 0
energy_clock: !byte 0
enemy_fire_timer: !byte 0
enemy_fire_cursor: !byte 0
projectile_cursor: !byte 0
score_bcd: !byte 0

drone_x: !fill DRONE_COUNT,0
drone_y: !fill DRONE_COUNT,0
drone_health: !fill DRONE_COUNT,0
drone_iframes: !fill DRONE_COUNT,0

proj_active: !fill PROJ_COUNT,0
proj_x: !fill PROJ_COUNT,0
proj_y: !fill PROJ_COUNT,0
proj_dx: !fill PROJ_COUNT,0
proj_dy: !fill PROJ_COUNT,0
proj_faction: !fill PROJ_COUNT,0
proj_damage: !fill PROJ_COUNT,0
proj_ttl: !fill PROJ_COUNT,0

spawn_x: !byte 0
spawn_y: !byte 0
spawn_dx: !byte 0
spawn_dy: !byte 0
spawn_faction: !byte 0
spawn_damage: !byte 0
spawn_ttl: !byte 0
candidate_x: !byte 0
candidate_y: !byte 0
distance_x: !byte 0
distance_y: !byte 0

hit_pending: !byte 0
hit_kind: !byte 0
hit_index: !byte 0
hit_damage: !byte 0
hit_faction: !byte 0

render_x: !fill SPRITE_COUNT,0
render_y: !fill SPRITE_COUNT,0
render_mask: !byte 0
render_slot: !byte 0
render_low: !byte 0
render_high: !byte 0

old_border: !byte 0
old_background: !byte 0
old_enable: !byte 0
old_x_msb: !byte 0
old_multicolor: !byte 0
old_expand_x: !byte 0
old_expand_y: !byte 0
old_priority: !byte 0
old_positions: !fill 16,0
old_pointers: !fill 8,0
old_colors: !fill 8,0
old_zp: !fill 4,0

* = $3000
player_sprite:
!byte %00011000,%00000000,%00000000
!byte %00111100,%00000000,%00000000
!byte %01111110,%00000000,%00000000
!byte %11011011,%00000000,%00000000
!byte %11111111,%00000000,%00000000
!byte %00111100,%00000000,%00000000
!byte %00111100,%00000000,%00000000
!byte %01111110,%00000000,%00000000
!fill 40,0
drone_sprite:
!byte %01111110,%00000000,%00000000
!byte %11111111,%00000000,%00000000
!byte %11011011,%00000000,%00000000
!byte %11111111,%00000000,%00000000
!byte %01100110,%00000000,%00000000
!byte %00111100,%00000000,%00000000
!byte %01011010,%00000000,%00000000
!byte %10000001,%00000000,%00000000
!fill 40,0
projectile_sprite:
!byte %00000000,%00000000,%00000000
!byte %00000000,%00000000,%00000000
!byte %00011000,%00000000,%00000000
!byte %00111100,%00000000,%00000000
!byte %00111100,%00000000,%00000000
!byte %00011000,%00000000,%00000000
!byte %00000000,%00000000,%00000000
!byte %00000000,%00000000,%00000000
!fill 40,0
