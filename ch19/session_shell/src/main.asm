!cpu 6510
!to "build/session_shell.prg", cbm

; SESSION SHELL
; Chapter 19 mini-project for the Commodore 64.
; ACME-compatible source, BASIC-launched with RUN.

* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00

* = $0810

SCREEN          = $0400
COLOR_RAM       = $d800
SPRITE_PTRS     = $07f8
!ifdef TEST {
JOY2            = test_joy
} else {
JOY2            = $dc00
}
VIC_SPR_ENABLE  = $d015
VIC_SPR_XMSB    = $d010
VIC_SPR_EXP_Y   = $d017
VIC_SPR_PRIORITY = $d01b
VIC_SPR_MC      = $d01c
VIC_SPR_EXP_X   = $d01d
VIC_BORDER      = $d020
VIC_BG          = $d021
VIC_MC0         = $d025
VIC_MC1         = $d026
VIC_SPR0_COLOR  = $d027
VIC_D011        = $d011
VIC_D016        = $d016
VIC_D018        = $d018
RASTER          = $d012
STOP_SCAN       = $ffe1

STATE_TITLE     = 0
STATE_PLAY      = 1
STATE_PAUSE     = 2
STATE_LOST      = 3
STATE_OVER      = 4

DIR_UP          = 1
DIR_DOWN        = 2
DIR_LEFT        = 4
DIR_RIGHT       = 8
BUTTON_FIRE     = 16

PLAYER_START_X  = 5
PLAYER_START_Y  = 12
MAX_HEALTH      = 3
START_LIVES     = 3
LOST_DELAY      = 90
CONTACT_DELAY   = 36

ZP_VECTOR_LO    = $fb
ZP_VECTOR_HI    = $fc
ZP_WORK_LO      = $fd
ZP_WORK_HI      = $fe

start:
    jsr acquire_host
    jsr configure_machine
    lda #STATE_TITLE
    jsr set_state

main_loop:
    jsr wait_frame
!ifdef TEST {
    jsr autopilot
}
    jsr snapshot_input
    jsr tick_timers
    jsr dispatch_state
    jsr publish_ui_snapshot
    jsr render_hud_if_dirty
    jsr render_sprites
    jsr STOP_SCAN
    beq release
    jmp main_loop

release:
    sei
    lda old_d011
    sta VIC_D011
    lda old_d016
    sta VIC_D016
    lda old_d018
    sta VIC_D018
    lda old_enable
    sta VIC_SPR_ENABLE
    lda old_xmsb
    sta VIC_SPR_XMSB
    lda old_expand_y
    sta VIC_SPR_EXP_Y
    lda old_priority
    sta VIC_SPR_PRIORITY
    lda old_multicolor
    sta VIC_SPR_MC
    lda old_expand_x
    sta VIC_SPR_EXP_X
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_mc0
    sta VIC_MC0
    lda old_mc1
    sta VIC_MC1
    ldx #2
@restore_sprites:
    txa
    asl
    tay
    lda old_sprite_x,x
    sta $d000,y
    lda old_sprite_y,x
    sta $d001,y
    lda old_sprite_color,x
    sta VIC_SPR0_COLOR,x
    lda old_sprite_ptr,x
    sta SPRITE_PTRS,x
    dex
    bpl @restore_sprites
    lda old_zp_fb
    sta ZP_VECTOR_LO
    lda old_zp_fc
    sta ZP_VECTOR_HI
    lda old_zp_fd
    sta ZP_WORK_LO
    lda old_zp_fe
    sta ZP_WORK_HI
    cli
    rts

acquire_host:
    lda VIC_D011
    sta old_d011
    lda VIC_D016
    sta old_d016
    lda VIC_D018
    sta old_d018
    lda VIC_SPR_ENABLE
    sta old_enable
    lda VIC_SPR_XMSB
    sta old_xmsb
    lda VIC_SPR_EXP_Y
    sta old_expand_y
    lda VIC_SPR_PRIORITY
    sta old_priority
    lda VIC_SPR_MC
    sta old_multicolor
    lda VIC_SPR_EXP_X
    sta old_expand_x
    lda VIC_BORDER
    sta old_border
    lda VIC_BG
    sta old_background
    lda VIC_MC0
    sta old_mc0
    lda VIC_MC1
    sta old_mc1
    ldx #2
@save_sprites:
    txa
    asl
    tay
    lda $d000,y
    sta old_sprite_x,x
    lda $d001,y
    sta old_sprite_y,x
    lda VIC_SPR0_COLOR,x
    sta old_sprite_color,x
    lda SPRITE_PTRS,x
    sta old_sprite_ptr,x
    dex
    bpl @save_sprites
    lda ZP_VECTOR_LO
    sta old_zp_fb
    lda ZP_VECTOR_HI
    sta old_zp_fc
    lda ZP_WORK_LO
    sta old_zp_fd
    lda ZP_WORK_HI
    sta old_zp_fe
    rts

configure_machine:
    sei
    lda #$14
    sta VIC_D018
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    sta VIC_SPR_EXP_Y
    sta VIC_SPR_PRIORITY
    sta VIC_SPR_MC
    sta VIC_SPR_EXP_X
    sta VIC_SPR_XMSB
    lda #6
    sta VIC_MC0
    lda #14
    sta VIC_MC1
    lda #1
    sta VIC_SPR0_COLOR
    lda #7
    sta VIC_SPR0_COLOR+1
    lda #2
    sta VIC_SPR0_COLOR+2
    lda #$c0
    sta SPRITE_PTRS
    lda #$c1
    sta SPRITE_PTRS+1
    lda #$c2
    sta SPRITE_PTRS+2
    lda #0
    sta joy_now
    sta joy_previous
    sta fire_edge
    sta high_score_lo
    sta high_score_hi
    sta hud_valid
    sta contact_timer
    sta extra_life_awarded
    sta frame_counter
    cli
    rts

wait_frame:
@leave_line:
    lda RASTER
    cmp #250
    beq @leave_line
@reach_line:
    lda RASTER
    cmp #250
    bne @reach_line
    rts

snapshot_input:
    lda JOY2
    eor #$ff
    and #$1f
    sta joy_now
    lda joy_previous
    eor #$ff
    and joy_now
    and #BUTTON_FIRE
    sta fire_edge
    lda joy_now
    sta joy_previous
    rts

tick_timers:
    inc frame_counter
    lda contact_timer
    beq @contact_done
    dec contact_timer
@contact_done:
    lda game_state
    cmp #STATE_LOST
    bne @done
    lda state_timer
    beq @done
    dec state_timer
@done:
    rts

dispatch_state:
    ldx game_state
    lda update_vectors_lo,x
    sta ZP_VECTOR_LO
    lda update_vectors_hi,x
    sta ZP_VECTOR_HI
    jmp (ZP_VECTOR_LO)

set_state:
    cmp game_state
    beq @same
    sta game_state
    lda #1
    sta hud_dirty
    ldx game_state
    lda entry_vectors_lo,x
    sta ZP_VECTOR_LO
    lda entry_vectors_hi,x
    sta ZP_VECTOR_HI
    jmp (ZP_VECTOR_LO)
@same:
    rts

update_title:
    lda fire_edge
    beq @done
    jsr start_new_session
    lda #STATE_PLAY
    jsr set_state
@done:
    rts

update_play:
    lda fire_edge
    beq @continue
    lda #STATE_PAUSE
    jsr set_state
    rts
@continue:
    jsr move_player
    jsr test_pickup
    jsr test_hazard
    rts

update_pause:
    lda fire_edge
    beq @done
    lda #STATE_PLAY
    jsr set_state
@done:
    rts

update_lost:
    lda state_timer
    bne @done
    jsr respawn_player
    lda #STATE_PLAY
    jsr set_state
@done:
    rts

update_over:
    lda fire_edge
    beq @done
    lda #STATE_TITLE
    jsr set_state
@done:
    rts

enter_title:
    lda #0
    sta VIC_SPR_ENABLE
    jsr draw_arena
    lda #STATE_TITLE
    jsr draw_state_banner
    rts

enter_play:
    jsr draw_arena
    rts

enter_pause:
    lda #STATE_PAUSE
    jsr draw_state_banner
    rts

enter_lost:
    lda #LOST_DELAY
    sta state_timer
    lda #0
    sta VIC_SPR_ENABLE
    lda #STATE_LOST
    jsr draw_state_banner
    rts

enter_over:
    jsr update_high_score
    lda #0
    sta VIC_SPR_ENABLE
    lda #STATE_OVER
    jsr draw_state_banner
    rts

start_new_session:
    lda #START_LIVES
    sta lives
    lda #MAX_HEALTH
    sta health
    lda #0
    sta score_lo
    sta score_hi
    sta extra_life_awarded
    sta pickup_index
    sta hazard_index
    sta contact_timer
    jsr respawn_player
    jsr place_pickup
    jsr place_hazard
    jsr publish_ui_snapshot
    rts

respawn_player:
    lda #PLAYER_START_X
    sta player_x
    lda #PLAYER_START_Y
    sta player_y
    lda #MAX_HEALTH
    sta health
    lda #CONTACT_DELAY
    sta contact_timer
    rts

move_player:
    lda frame_counter
    and #3
    bne @done
    lda joy_now
    and #DIR_UP
    beq @down
    lda player_y
    cmp #3
    beq @down
    dec player_y
@down:
    lda joy_now
    and #DIR_DOWN
    beq @left
    lda player_y
    cmp #22
    beq @left
    inc player_y
@left:
    lda joy_now
    and #DIR_LEFT
    beq @right
    lda player_x
    cmp #1
    beq @right
    dec player_x
@right:
    lda joy_now
    and #DIR_RIGHT
    beq @done
    lda player_x
    cmp #38
    beq @done
    inc player_x
@done:
    rts

test_pickup:
    lda player_x
    cmp pickup_x
    bne @done
    lda player_y
    cmp pickup_y
    bne @done
    jsr add_score_ten
    inc pickup_index
    lda pickup_index
    and #7
    sta pickup_index
    jsr place_pickup
    jsr award_extra_life
@done:
    rts

test_hazard:
    lda contact_timer
    bne @done
    lda player_x
    cmp hazard_x
    bne @done
    lda player_y
    cmp hazard_y
    bne @done
    lda health
    beq @done
    dec health
    lda #CONTACT_DELAY
    sta contact_timer
    inc hazard_index
    lda hazard_index
    and #7
    sta hazard_index
    jsr place_hazard
    lda health
    bne @done
    jsr commit_life_loss
@done:
    rts

commit_life_loss:
    lda lives
    beq @game_over
    dec lives
    beq @game_over
    lda #STATE_LOST
    jsr set_state
    rts
@game_over:
    lda #STATE_OVER
    jsr set_state
    rts

add_score_ten:
    lda score_lo
    clc
    adc #$10
    cmp #$a0
    bcc @store_low
    lda #0
    sta score_lo
    jsr increment_bcd_high
    jsr update_high_score
    rts
@store_low:
    sta score_lo
    jsr update_high_score
    rts

increment_bcd_high:
    lda score_hi
    cmp #$99
    beq @maximum
    and #$0f
    cmp #9
    bcc @simple
    lda score_hi
    clc
    adc #7
    sta score_hi
    rts
@simple:
    inc score_hi
    rts
@maximum:
    lda #$90
    sta score_lo
    rts

update_high_score:
    lda score_hi
    cmp high_score_hi
    bcc @done
    bne @copy
    lda score_lo
    cmp high_score_lo
    bcc @done
@copy:
    lda score_hi
    sta high_score_hi
    lda score_lo
    sta high_score_lo
@done:
    rts

award_extra_life:
    lda extra_life_awarded
    bne @done
    lda score_hi
    beq @done
    lda lives
    cmp #9
    bcs @mark
    inc lives
@mark:
    lda #1
    sta extra_life_awarded
@done:
    rts

place_pickup:
    ldx pickup_index
    lda pickup_positions_x,x
    sta pickup_x
    lda pickup_positions_y,x
    sta pickup_y
    rts

place_hazard:
    ldx hazard_index
    lda hazard_positions_x,x
    sta hazard_x
    lda hazard_positions_y,x
    sta hazard_y
    rts

publish_ui_snapshot:
    lda hud_valid
    bne @compare
    lda #1
    sta hud_valid
    sta hud_dirty
    jmp @copy_all
@compare:
    lda health
    cmp ui_health
    bne @changed
    lda lives
    cmp ui_lives
    bne @changed
    lda score_lo
    cmp ui_score_lo
    bne @changed
    lda score_hi
    cmp ui_score_hi
    bne @changed
    lda high_score_lo
    cmp ui_high_lo
    bne @changed
    lda high_score_hi
    cmp ui_high_hi
    bne @changed
    lda game_state
    cmp ui_state
    beq @done
@changed:
    lda #1
    sta hud_dirty
@copy_all:
    lda health
    sta ui_health
    lda lives
    sta ui_lives
    lda score_lo
    sta ui_score_lo
    lda score_hi
    sta ui_score_hi
    lda high_score_lo
    sta ui_high_lo
    lda high_score_hi
    sta ui_high_hi
    lda game_state
    sta ui_state
@done:
    rts

render_hud_if_dirty:
    lda hud_dirty
    bne @render
    rts
@render:
    lda #0
    sta hud_dirty
    ldx #39
@copy_template:
    lda hud_template,x
    sta SCREEN,x
    lda #1
    sta COLOR_RAM,x
    dex
    bpl @copy_template
    lda ui_health
    ora #$30
    sta SCREEN+11
    lda ui_lives
    ora #$30
    sta SCREEN+16
    lda ui_score_hi
    jsr split_bcd
    stx SCREEN+21
    sta SCREEN+22
    lda ui_score_lo
    jsr split_bcd
    stx SCREEN+23
    sta SCREEN+24
    lda ui_high_hi
    jsr split_bcd
    stx SCREEN+29
    sta SCREEN+30
    lda ui_high_lo
    jsr split_bcd
    stx SCREEN+31
    sta SCREEN+32
    lda ui_state
    asl
    asl
    tax
    ldy #0
@state_label:
    lda state_labels,x
    sta SCREEN+34,y
    inx
    iny
    cpy #4
    bne @state_label
    rts

split_bcd:
    pha
    and #$0f
    ora #$30
    sta digit_low
    pla
    lsr
    lsr
    lsr
    lsr
    ora #$30
    tax
    lda digit_low
    rts

render_sprites:
    lda game_state
    cmp #STATE_PLAY
    beq @active
    cmp #STATE_PAUSE
    beq @active
    lda #0
    sta VIC_SPR_ENABLE
    rts
@active:
    lda #7
    sta VIC_SPR_ENABLE
    lda #0
    sta render_xmsb
    lda player_x
    ldx #0
    jsr render_one_x
    lda pickup_x
    ldx #1
    jsr render_one_x
    lda hazard_x
    ldx #2
    jsr render_one_x
    lda player_y
    ldx #0
    jsr render_one_y
    lda pickup_y
    ldx #1
    jsr render_one_y
    lda hazard_y
    ldx #2
    jsr render_one_y
    lda render_xmsb
    sta VIC_SPR_XMSB
    rts

render_one_x:
    sta render_lo
    lda #0
    sta render_hi
    asl render_lo
    rol render_hi
    asl render_lo
    rol render_hi
    asl render_lo
    rol render_hi
    lda render_lo
    clc
    adc #24
    sta render_lo
    lda render_hi
    adc #0
    sta render_hi
    txa
    asl
    tay
    lda render_lo
    sta $d000,y
    lda render_hi
    beq @done
    lda sprite_bits,x
    ora render_xmsb
    sta render_xmsb
@done:
    rts

render_one_y:
    sta render_lo
    asl render_lo
    asl render_lo
    asl render_lo
    lda render_lo
    clc
    adc #50
    sta render_lo
    txa
    asl
    tay
    lda render_lo
    sta $d001,y
    rts

draw_arena:
    jsr clear_screen
    ldx #39
@top_bottom:
    lda #$23
    sta SCREEN+80,x
    sta SCREEN+920,x
    lda #12
    sta COLOR_RAM+80,x
    sta COLOR_RAM+920,x
    dex
    bpl @top_bottom
    lda #<(SCREEN+120)
    sta ZP_WORK_LO
    lda #>(SCREEN+120)
    sta ZP_WORK_HI
    ldx #20
@sides:
    ldy #0
    lda #$23
    sta (ZP_WORK_LO),y
    ldy #39
    sta (ZP_WORK_LO),y
    clc
    lda ZP_WORK_LO
    adc #40
    sta ZP_WORK_LO
    bcc @no_carry
    inc ZP_WORK_HI
@no_carry:
    dex
    bne @sides
    lda #1
    sta hud_dirty
    rts

clear_screen:
    lda #$20
    ldx #0
@screen_loop:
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
    bne @screen_loop
    rts

draw_state_banner:
    asl
    tax
    lda banner_vectors_lo,x
    sta ZP_VECTOR_LO
    lda banner_vectors_hi,x
    sta ZP_VECTOR_HI
    ldy #19
@copy:
    lda (ZP_VECTOR_LO),y
    sta SCREEN+490,y
    lda #7
    sta COLOR_RAM+490,y
    dey
    bpl @copy
    rts

hud_template:
    !scr "mission hp:0 lv:0 sc:0000 hi:0000 ----  "

state_labels:
    !scr "titlplaypauslostover"

banner_title:
    !scr "  fire starts game  "
banner_play:
    !scr "                    "
banner_pause:
    !scr "   paused - fire    "
banner_lost:
    !scr "     life lost      "
banner_over:
    !scr "  game over - fire  "

entry_vectors_lo:
    !byte <enter_title,<enter_play,<enter_pause
    !byte <enter_lost,<enter_over
entry_vectors_hi:
    !byte >enter_title,>enter_play,>enter_pause
    !byte >enter_lost,>enter_over
update_vectors_lo:
    !byte <update_title,<update_play,<update_pause
    !byte <update_lost,<update_over
update_vectors_hi:
    !byte >update_title,>update_play,>update_pause
    !byte >update_lost,>update_over
banner_vectors_lo:
    !byte <banner_title,<banner_title
    !byte <banner_play,<banner_play
    !byte <banner_pause,<banner_pause
    !byte <banner_lost,<banner_lost
    !byte <banner_over,<banner_over
banner_vectors_hi:
    !byte >banner_title,>banner_title
    !byte >banner_play,>banner_play
    !byte >banner_pause,>banner_pause
    !byte >banner_lost,>banner_lost
    !byte >banner_over,>banner_over

pickup_positions_x:
    !byte 12,30,20,7,34,25,15,36
pickup_positions_y:
    !byte 6,18,9,20,5,15,17,10
hazard_positions_x:
    !byte 32,9,26,18,35,13,29,22
hazard_positions_y:
    !byte 7,17,20,5,14,9,11,19
sprite_bits:
    !byte 1,2,4

test_joy:           !byte $ff
!ifdef TEST {
; A test-only autopilot: it plays through the joystick byte, never by touching the game's state.
autopilot:
    lda game_state
    cmp #STATE_PLAY
    beq ap_play
    lda frame_counter       ; outside PLAY: a short fire press every 32 frames
    and #31
    bne ap_idle
    lda #$ef
    sta test_joy
    rts
ap_idle:
    lda #$ff
    sta test_joy
    rts
ap_play:
    lda score_hi            ; three pickups first (score $0030) ...
    bne ap_hazard
    lda score_lo
    cmp #$30
    bcs ap_hazard
    lda pickup_x
    sta ap_tx
    lda pickup_y
    sta ap_ty
    jmp ap_steer
ap_hazard:                  ; ... then walk into the hazard
    lda hazard_x
    sta ap_tx
    lda hazard_y
    sta ap_ty
ap_steer:
    lda #$ff
    sta ap_joy
    lda player_x
    cmp ap_tx
    beq ap_y
    bcs +
    lda ap_joy
    and #$f7                ; right
    sta ap_joy
    jmp ap_y
+   lda ap_joy
    and #$fb                ; left
    sta ap_joy
ap_y:
    lda player_y
    cmp ap_ty
    beq ap_done
    bcs +
    lda ap_joy
    and #$fd                ; down
    sta ap_joy
    jmp ap_done
+   lda ap_joy
    and #$fe                ; up
    sta ap_joy
ap_done:
    lda ap_joy
    sta test_joy
    rts
ap_tx:  !byte 0
ap_ty:  !byte 0
ap_joy: !byte 0
}
game_state:         !byte $ff
state_timer:        !byte 0
frame_counter:      !byte 0
joy_now:            !byte 0
joy_previous:       !byte 0
fire_edge:          !byte 0
player_x:           !byte 0
player_y:           !byte 0
pickup_x:           !byte 0
pickup_y:           !byte 0
hazard_x:           !byte 0
hazard_y:           !byte 0
pickup_index:       !byte 0
hazard_index:       !byte 0
health:             !byte 0
lives:              !byte 0
contact_timer:      !byte 0
score_lo:           !byte 0
score_hi:           !byte 0
high_score_lo:      !byte 0
high_score_hi:      !byte 0
extra_life_awarded: !byte 0
hud_valid:          !byte 0
hud_dirty:          !byte 0
ui_health:          !byte 0
ui_lives:           !byte 0
ui_score_lo:        !byte 0
ui_score_hi:        !byte 0
ui_high_lo:         !byte 0
ui_high_hi:         !byte 0
ui_state:           !byte 0
digit_low:          !byte 0
render_lo:          !byte 0
render_hi:          !byte 0
render_xmsb:        !byte 0

old_d011:           !byte 0
old_d016:           !byte 0
old_d018:           !byte 0
old_enable:         !byte 0
old_xmsb:           !byte 0
old_expand_y:       !byte 0
old_priority:       !byte 0
old_multicolor:     !byte 0
old_expand_x:       !byte 0
old_border:         !byte 0
old_background:     !byte 0
old_mc0:            !byte 0
old_mc1:            !byte 0
old_zp_fb:          !byte 0
old_zp_fc:          !byte 0
old_zp_fd:          !byte 0
old_zp_fe:          !byte 0
old_sprite_x:       !fill 3,0
old_sprite_y:       !fill 3,0
old_sprite_color:   !fill 3,0
old_sprite_ptr:     !fill 3,0

* = $3000
player_sprite:
    !byte $00,$18,$00,$00,$3c,$00,$00,$7e,$00
    !byte $00,$db,$00,$00,$ff,$00,$00,$7e,$00
    !byte $00,$3c,$00,$00,$24,$00,$00,$66,$00
    !byte $00,$c3,$00,$01,$81,$80,$03,$00,$c0
    !byte $06,$00,$60,$0c,$00,$30,$18,$00,$18
    !byte $30,$00,$0c,$60,$00,$06,$40,$00,$02
    !byte $00,$00,$00,$00,$00,$00,$00,$00,$00
    !byte 0

pickup_sprite:
    !byte $00,$18,$00,$00,$3c,$00,$00,$7e,$00
    !byte $00,$ff,$00,$01,$ff,$80,$03,$ff,$c0
    !byte $07,$ff,$e0,$0f,$ff,$f0,$1f,$ff,$f8
    !byte $0f,$ff,$f0,$07,$ff,$e0,$03,$ff,$c0
    !byte $01,$ff,$80,$00,$ff,$00,$00,$7e,$00
    !byte $00,$3c,$00,$00,$18,$00,$00,$00,$00
    !byte $00,$00,$00,$00,$00,$00,$00,$00,$00
    !byte 0

hazard_sprite:
    !byte $00,$81,$00,$01,$c3,$80,$03,$e7,$c0
    !byte $07,$ff,$e0,$0f,$7e,$f0,$1e,$3c,$78
    !byte $3c,$18,$3c,$78,$18,$1e,$f0,$3c,$0f
    !byte $e0,$7e,$07,$c0,$ff,$03,$81,$ff,$81
    !byte $03,$ff,$c0,$07,$db,$e0,$0f,$99,$f0
    !byte $1f,$18,$f8,$3e,$18,$7c,$7c,$18,$3e
    !byte $00,$00,$00,$00,$00,$00,$00,$00,$00
    !byte 0
