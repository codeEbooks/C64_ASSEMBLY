!cpu 6510
!to "build/room_ledger.prg", cbm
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
SPR_DATA     = $3f00
MAP_A        = $3000
MAP_B        = $3100
CHROUT       = $ffd2
STOP         = $ffe1
FRAME_LINE   = 250

MAP_W        = 20
MAP_H        = 11
MAP_SIZE     = 220
ROOM_COUNT   = 3
TILE_COUNT   = 7
MAX_SPAWNS   = 4
NO_ROOM      = $ff

TILE_FLOOR   = 0
TILE_WALL    = 1
TILE_EXIT    = 2
TILE_KEY     = 3
TILE_GATE    = 4
TILE_HAZARD  = 5
TILE_RELIC   = 6

PROP_SOLID   = $01
PROP_EXIT    = $02
PROP_COLLECT = $04
PROP_DAMAGE  = $08

FLAG_KEY     = $01
FLAG_RELIC   = $02

ACT_UP       = $01
ACT_DOWN     = $02
ACT_LEFT     = $04
ACT_RIGHT    = $08
ACT_FIRE     = $10

DIR_UP       = 0
DIR_DOWN     = 1
DIR_LEFT     = 2
DIR_RIGHT    = 3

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
    lda SPR_PTR
    sta old_pointer
    lda $d027
    sta old_sprite_color
    ldx #3
@save_zp:
    lda zp_src,x
    sta old_zp,x
    dex
    bpl @save_zp

    lda #147
    jsr CHROUT
    lda #0
    sta $d020
    sta $d021
    sta progress_flags
    sta input_prev
    sta move_delay
    lda #NO_ROOM
    sta current_room
    lda #<MAP_A
    sta map_current_lo
    lda #>MAP_A
    sta map_current_hi
    lda #<MAP_B
    sta map_stage_lo
    lda #>MAP_B
    sta map_stage_hi
    jsr copy_sprite
    lda #$fc
    sta SPR_PTR
    lda #1
    sta $d015
    lda #0
    sta $d01c
    sta $d01d
    sta $d017
    sta $d01b
    lda #7
    sta $d027

    lda #0
    ldx #2
    ldy #5
    jsr request_room
    bcc @ready
    jsr show_load_error
@ready:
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
    jsr render_player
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
    lda old_pointer
    sta SPR_PTR
    lda old_sprite_color
    sta $d027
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
@leave_old:
    lda $d012
    cmp #FRAME_LINE
    beq @leave_old
@find_new:
    lda $d012
    cmp #FRAME_LINE
    bne @find_new
    rts

snapshot_input:
    lda JOY2
    eor #$ff
    and #$1f
    sta input_now
    eor input_prev
    and input_now
    sta input_pressed
    lda input_now
    sta input_prev
    rts

update_player:
    lda input_pressed
    and #ACT_FIRE
    beq @directions
    jsr reload_current
    rts
@directions:
    lda input_now
    and #$0f
    bne @held
    lda #0
    sta move_delay
    rts
@held:
    lda move_delay
    beq @move
    dec move_delay
    rts
@move:
    lda #6
    sta move_delay
    lda input_now
    and #ACT_UP
    beq @down
    lda #DIR_UP
    jmp @try
@down:
    lda input_now
    and #ACT_DOWN
    beq @left
    lda #DIR_DOWN
    jmp @try
@left:
    lda input_now
    and #ACT_LEFT
    beq @right
    lda #DIR_LEFT
    jmp @try
@right:
    lda #DIR_RIGHT
@try:
    sta move_dir
    jsr attempt_move
    rts

attempt_move:
    lda player_x
    sta target_x
    lda player_y
    sta target_y
    lda move_dir
    cmp #DIR_UP
    bne @not_up
    lda target_y
    bne @up_valid
    rts
@up_valid:
    dec target_y
    jmp @inspect
@not_up:
    cmp #DIR_DOWN
    bne @not_down
    lda target_y
    cmp #MAP_H-1
    bne @down_valid
    rts
@down_valid:
    inc target_y
    jmp @inspect
@not_down:
    cmp #DIR_LEFT
    bne @right
    lda target_x
    bne @left_valid
    rts
@left_valid:
    dec target_x
    jmp @inspect
@right:
    lda target_x
    cmp #MAP_W-1
    bne @right_valid
    rts
@right_valid:
    inc target_x
@inspect:
    jsr tile_at_target
    sta target_tile
    tax
    lda tile_properties,x
    sta target_properties
    and #PROP_EXIT
    beq @not_exit
    jsr transition_by_direction
    rts
@not_exit:
    lda target_properties
    and #PROP_SOLID
    bne @blocked
    jsr spawn_at_target
    bcc @no_spawn
    jsr reload_current
    rts
@no_spawn:
    lda target_properties
    and #PROP_DAMAGE
    beq @safe
    jsr reload_current
    rts
@safe:
    lda target_x
    sta player_x
    lda target_y
    sta player_y
    lda target_properties
    and #PROP_COLLECT
    beq @blocked
    jsr collect_target
@blocked:
    rts

tile_at_target:
    ldy target_y
    lda map_current_lo
    clc
    adc row_offset_lo,y
    sta zp_src
    lda map_current_hi
    adc row_offset_hi,y
    sta zp_src+1
    ldy target_x
    lda (zp_src),y
    rts

spawn_at_target:
    ldx #0
@loop:
    cpx spawn_count
    beq @clear
    lda spawn_x,x
    cmp target_x
    bne @next
    lda spawn_y,x
    cmp target_y
    beq @hit
@next:
    inx
    bne @loop
@clear:
    clc
    rts
@hit:
    stx collision_spawn
    sec
    rts

collect_target:
    lda target_tile
    cmp #TILE_KEY
    bne @relic
    lda progress_flags
    ora #FLAG_KEY
    sta progress_flags
    bne @remove
@relic:
    cmp #TILE_RELIC
    bne @done
    lda progress_flags
    ora #FLAG_RELIC
    sta progress_flags
@remove:
    ldy target_x
    lda #TILE_FLOOR
    sta (zp_src),y
    inc world_revision
    jsr render_room
@done:
    rts

reload_current:
    ldy current_room
    lda room_default_x,y
    tax
    lda room_default_y,y
    sta target_y
    lda current_room
    ldy target_y
    jsr request_room
    rts

transition_by_direction:
    ldy current_room
    lda move_dir
    cmp #DIR_UP
    bne @down
    lda room_exit_up,y
    ldx player_x
    ldy #MAP_H-2
    jmp @request
@down:
    cmp #DIR_DOWN
    bne @left
    ldy current_room
    lda room_exit_down,y
    ldx player_x
    ldy #1
    jmp @request
@left:
    cmp #DIR_LEFT
    bne @right
    ldy current_room
    lda room_exit_left,y
    ldx #MAP_W-2
    ldy player_y
    jmp @request
@right:
    ldy current_room
    lda room_exit_right,y
    ldx #1
    ldy player_y
@request:
    cmp #NO_ROOM
    beq @blocked
    jsr request_room
    bcc @blocked
    jsr show_load_error
@blocked:
    rts

request_room:
    cmp #ROOM_COUNT
    bcs @invalid
    cpx #MAP_W
    bcs @bad_entry
    cpy #MAP_H
    bcs @bad_entry
    sta pending_room
    stx pending_entry_x
    sty pending_entry_y
    jsr load_room_transaction
    rts
@invalid:
    lda #1
    sta load_error
    sec
    rts
@bad_entry:
    lda #8
    sta load_error
    sec
    rts

load_room_transaction:
    lda #0
    sta load_error
    jsr decode_pending_map
    bcs @failed
    jsr apply_progress_patches
    jsr validate_pending_entry
    bcs @failed
    jsr stage_spawn_records
    bcs @failed
    jsr commit_room
    clc
    rts
@failed:
    sec
    rts

decode_pending_map:
    ldy pending_room
    lda room_map_lo,y
    sta zp_src
    lda room_map_hi,y
    sta zp_src+1
    lda map_stage_lo
    sta zp_dst
    lda map_stage_hi
    sta zp_dst+1
    lda #MAP_SIZE
    sta decode_remaining
@pair:
    jsr read_source
    beq @bad_stream
    sta run_count
    jsr read_source
    cmp #TILE_COUNT
    bcs @bad_tile
    sta run_tile
    lda run_count
    cmp decode_remaining
    bcc @write
    beq @write
    bcs @bad_length
@write:
    ldy #0
    lda run_tile
    sta (zp_dst),y
    jsr increment_dst
    dec decode_remaining
    dec run_count
    bne @write
    lda decode_remaining
    bne @pair
    jsr read_source
    bne @bad_length
    clc
    rts
@bad_stream:
    lda #2
    bne @error
@bad_tile:
    lda #3
    bne @error
@bad_length:
    lda #4
@error:
    sta load_error
    sec
    rts

read_source:
    ldy #0
    lda (zp_src),y
    inc zp_src
    bne @done
    inc zp_src+1
@done:
    cmp #0                  ; the callers test Z: make it describe the byte read,
    rts                     ; not the pointer increment (first-edition bug)

increment_dst:
    inc zp_dst
    bne @done
    inc zp_dst+1
@done:
    rts

apply_progress_patches:
    lda map_stage_lo
    sta zp_dst
    lda map_stage_hi
    sta zp_dst+1
    lda pending_room
    bne @room_one
    lda progress_flags
    and #FLAG_KEY
    beq @done
    ldy #104
    lda #TILE_FLOOR
    sta (zp_dst),y
    rts
@room_one:
    cmp #1
    bne @room_two
    lda progress_flags
    and #FLAG_KEY
    beq @done
    ldy #116
    lda #TILE_FLOOR
    sta (zp_dst),y
    rts
@room_two:
    lda progress_flags
    and #FLAG_RELIC
    beq @done
    ldy #88
    lda #TILE_FLOOR
    sta (zp_dst),y
@done:
    rts

validate_pending_entry:
    ldy pending_entry_y
    lda map_stage_lo
    clc
    adc row_offset_lo,y
    sta zp_dst
    lda map_stage_hi
    adc row_offset_hi,y
    sta zp_dst+1
    ldy pending_entry_x
    lda (zp_dst),y
    tax
    lda tile_properties,x
    and #PROP_SOLID
    bne @blocked
    clc
    rts
@blocked:
    lda #9
    sta load_error
    sec
    rts

stage_spawn_records:
    ldy pending_room
    lda room_spawn_lo,y
    sta zp_src
    lda room_spawn_hi,y
    sta zp_src+1
    jsr read_source
    cmp #MAX_SPAWNS+1
    bcs @bad_count
    sta stage_spawn_count
    tax
    beq @ok
    ldx #0
@record:
    jsr read_source
    cmp #MAP_W
    bcs @bad_coordinate
    sta stage_spawn_x,x
    jsr read_source
    cmp #MAP_H
    bcs @bad_coordinate
    sta stage_spawn_y,x
    jsr read_source
    cmp #3
    bcs @bad_kind
    sta stage_spawn_kind,x
    inx
    cpx stage_spawn_count
    bne @record
@ok:
    clc
    rts
@bad_count:
    lda #5
    bne @error
@bad_coordinate:
    lda #6
    bne @error
@bad_kind:
    lda #7
@error:
    sta load_error
    sec
    rts

commit_room:
    lda map_current_lo
    pha
    lda map_stage_lo
    sta map_current_lo
    pla
    sta map_stage_lo
    lda map_current_hi
    pha
    lda map_stage_hi
    sta map_current_hi
    pla
    sta map_stage_hi
    lda pending_room
    sta current_room
    lda pending_entry_x
    sta player_x
    lda pending_entry_y
    sta player_y
    lda stage_spawn_count
    sta spawn_count
    ldx #0
@copy_spawn:
    cpx spawn_count
    beq @published
    lda stage_spawn_x,x
    sta spawn_x,x
    lda stage_spawn_y,x
    sta spawn_y,x
    lda stage_spawn_kind,x
    sta spawn_kind,x
    inx
    bne @copy_spawn
@published:
    inc world_revision
    jsr render_room
    rts

render_room:
    lda #1
    ldx #0
@color:
    sta COLOR,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$300,x
    inx
    bne @color
    lda map_current_lo
    sta zp_src
    lda map_current_hi
    sta zp_src+1
    lda #<SCREEN
    sta zp_dst
    lda #>SCREEN
    sta zp_dst+1
    lda #MAP_H
    sta rows_left
@row:
    lda #0
    sta map_column
    sta screen_column
@tile:
    ldy map_column
    lda (zp_src),y
    tax
    lda tile_top_left,x
    ldy screen_column
    sta (zp_dst),y
    iny
    lda tile_top_right,x
    sta (zp_dst),y
    tya
    clc
    adc #39
    tay
    lda tile_bottom_left,x
    sta (zp_dst),y
    iny
    lda tile_bottom_right,x
    sta (zp_dst),y
    inc map_column
    inc screen_column
    inc screen_column
    lda map_column
    cmp #MAP_W
    bne @tile
    jsr add_source_row
    jsr add_screen_rows
    dec rows_left
    bne @row
    jsr render_spawns
    jsr render_status
    rts

add_source_row:
    lda zp_src
    clc
    adc #MAP_W
    sta zp_src
    bcc @done
    inc zp_src+1
@done:
    rts

add_screen_rows:
    lda zp_dst
    clc
    adc #80
    sta zp_dst
    bcc @done
    inc zp_dst+1
@done:
    rts

render_spawns:
    ldx #0
@loop:
    cpx spawn_count
    beq @done
    stx render_index
    lda spawn_y,x
    tay
    lda screen_row_lo,y
    sta zp_dst
    lda screen_row_hi,y
    sta zp_dst+1
    ldx render_index
    lda spawn_x,x
    asl
    tay
    lda spawn_kind,x
    clc
    adc #23
    sta (zp_dst),y
    ldx render_index
    inx
    bne @loop
@done:
    rts

render_status:
    ldx #0
@copy:
    lda status_template,x
    sta SCREEN+920,x
    inx
    cpx #27
    bne @copy
    lda current_room
    clc
    adc #49
    sta SCREEN+925
    lda progress_flags
    and #FLAG_KEY
    beq @key_zero
    lda #49
    bne @show_key
@key_zero:
    lda #48
@show_key:
    sta SCREEN+931
    lda progress_flags
    and #FLAG_RELIC
    beq @relic_zero
    lda #49
    bne @show_relic
@relic_zero:
    lda #48
@show_relic:
    sta SCREEN+939
    lda world_revision
    lsr
    lsr
    lsr
    lsr
    tax
    lda hex_screen,x
    sta SCREEN+945
    lda world_revision
    and #$0f
    tax
    lda hex_screen,x
    sta SCREEN+946
    lda progress_flags
    and #FLAG_RELIC
    beq @normal_border
    lda #7
    bne @border
@normal_border:
    lda #0
@border:
    sta $d020
    rts

render_player:
    ldx player_x
    lda sprite_x_lo,x
    sta $d000
    lda $d010
    and #$fe
    ora sprite_x_hi,x
    sta $d010
    ldx player_y
    lda sprite_y,x
    sta $d001
    rts

show_load_error:
    lda #2
    sta $d020
    rts

copy_sprite:
    ldx #0
@copy:
    lda player_sprite,x
    sta SPR_DATA,x
    inx
    cpx #64
    bne @copy
    rts

tick:             !byte 0
test_joy:         !byte $ff
!ifdef TEST {
script:
    !fill 20, $ff
    !fill 236, $f7          ; hold right
}
map_current_lo:   !byte 0
map_current_hi:   !byte 0
map_stage_lo:     !byte 0
map_stage_hi:     !byte 0
current_room:     !byte 0
pending_room:     !byte 0
pending_entry_x:  !byte 0
pending_entry_y:  !byte 0
player_x:         !byte 0
player_y:         !byte 0
target_x:         !byte 0
target_y:         !byte 0
target_tile:      !byte 0
target_properties: !byte 0
move_dir:         !byte 0
move_delay:       !byte 0
input_now:        !byte 0
input_prev:       !byte 0
input_pressed:    !byte 0
progress_flags:   !byte 0
world_revision:   !byte 0
load_error:       !byte 0
decode_remaining: !byte 0
run_count:        !byte 0
run_tile:         !byte 0
rows_left:        !byte 0
map_column:       !byte 0
screen_column:    !byte 0
render_index:     !byte 0
collision_spawn:  !byte 0
spawn_count:      !byte 0
stage_spawn_count: !byte 0

spawn_x:          !fill MAX_SPAWNS,0
spawn_y:          !fill MAX_SPAWNS,0
spawn_kind:       !fill MAX_SPAWNS,0
stage_spawn_x:    !fill MAX_SPAWNS,0
stage_spawn_y:    !fill MAX_SPAWNS,0
stage_spawn_kind: !fill MAX_SPAWNS,0

old_zp:           !fill 4,0
old_border:       !byte 0
old_background:   !byte 0
old_enable:       !byte 0
old_x_msb:        !byte 0
old_multicolor:   !byte 0
old_expand_x:     !byte 0
old_expand_y:     !byte 0
old_priority:     !byte 0
old_pointer:      !byte 0
old_sprite_color: !byte 0

tile_properties:
!byte 0,PROP_SOLID,PROP_EXIT,PROP_COLLECT
!byte PROP_SOLID,PROP_DAMAGE,PROP_COLLECT

tile_top_left:    !byte 32,160,62,11,7,94,18
tile_top_right:   !byte 32,160,62,11,7,94,18
tile_bottom_left: !byte 46,160,62,11,7,94,18
tile_bottom_right: !byte 32,160,62,11,7,94,18

room_map_lo: !byte <room0_map,<room1_map,<room2_map
room_map_hi: !byte >room0_map,>room1_map,>room2_map
room_spawn_lo:
!byte <room0_spawns,<room1_spawns,<room2_spawns
room_spawn_hi:
!byte >room0_spawns,>room1_spawns,>room2_spawns

room_exit_up:    !byte NO_ROOM,NO_ROOM,NO_ROOM
room_exit_down:  !byte NO_ROOM,NO_ROOM,NO_ROOM
room_exit_left:  !byte NO_ROOM,0,1
room_exit_right: !byte 1,2,NO_ROOM
room_default_x:  !byte 2,1,18
room_default_y:  !byte 5,5,5

row_offset_lo:
!byte <0,<20,<40,<60,<80,<100
!byte <120,<140,<160,<180,<200
row_offset_hi:
!byte >0,>20,>40,>60,>80,>100
!byte >120,>140,>160,>180,>200

screen_row_lo:
!byte <SCREEN,<(SCREEN+80),<(SCREEN+160)
!byte <(SCREEN+240),<(SCREEN+320),<(SCREEN+400)
!byte <(SCREEN+480),<(SCREEN+560),<(SCREEN+640)
!byte <(SCREEN+720),<(SCREEN+800)
screen_row_hi:
!byte >SCREEN,>(SCREEN+80),>(SCREEN+160)
!byte >(SCREEN+240),>(SCREEN+320),>(SCREEN+400)
!byte >(SCREEN+480),>(SCREEN+560),>(SCREEN+640)
!byte >(SCREEN+720),>(SCREEN+800)

sprite_x_lo:
!byte 24,40,56,72,88,104,120,136,152,168
!byte 184,200,216,232,248,8,24,40,56,72
sprite_x_hi:
!byte 0,0,0,0,0,0,0,0,0,0
!byte 0,0,0,0,0,1,1,1,1,1
sprite_y:
!byte 50,66,82,98,114,130,146,162,178,194,210

status_template:
!scr "room 0 key 0 relic 0 rev 00"
hex_screen:
!scr "0123456789abcdef"

room0_spawns:
!byte 2,12,3,1,15,8,1
room1_spawns:
!byte 3,5,1,1,12,6,1,16,8,2
room2_spawns:
!byte 2,3,8,2,15,3,1
room0_map:
!byte 21,1,18,0,2,1,2,0,4,1,12,0
!byte 2,1,2,0,1,1,2,0,1,1,5,0
!byte 2,5,5,0,2,1,2,0,1,1,2,0
!byte 1,1,12,0,2,1,3,0,1,3,14,0
!byte 1,2,1,1,2,0,1,1,2,0,1,1
!byte 12,0,2,1,2,0,4,1,12,0,2,1
!byte 18,0,2,1,18,0,21,1,0
room1_map:
!byte 21,1,18,0,2,1,4,0,4,1,10,0
!byte 2,1,4,0,1,1,2,0,1,1,4,0
!byte 2,5,4,0,2,1,4,0,1,1,2,0
!byte 1,1,10,0,1,1,1,2,15,0,1,4
!byte 2,0,1,2,1,1,4,0,1,1,2,0
!byte 1,1,10,0,2,1,4,0,4,1,10,0
!byte 2,1,11,0,2,5,5,0,2,1,18,0
!byte 21,1,0
room2_map:
!byte 21,1,18,0,2,1,4,0,6,1,8,0
!byte 2,1,4,0,1,1,4,0,1,1,8,0
!byte 2,1,4,0,1,1,2,0,1,6,1,0
!byte 1,1,8,0,1,1,1,2,4,0,1,1
!byte 4,0,1,1,8,0,2,1,4,0,6,1
!byte 8,0,2,1,18,0,2,1,5,0,2,5
!byte 11,0,2,1,18,0,21,1,0
player_sprite:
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
