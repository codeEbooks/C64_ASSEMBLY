!cpu 6510
!to "build/final_fortress.prg", cbm
* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00
* = $0810
SCREEN      = $0400
COLOR_RAM   = $d800
SPR_PTR     = $07f8
SPR_BASE    = $0e00
VIC_SPR_EN  = $d015
VIC_X_MSB   = $d010
VIC_MEM     = $d018
VIC_BORDER  = $d020
VIC_BG      = $d021
VIC_IRQ     = $d019
VIC_MASK    = $d01a
VIC_RASTER  = $d012
VIC_CTRL1   = $d011
!ifdef TEST {
JOY2        = test_joy
} else {
JOY2        = $dc00
}
CIA2_PORTA  = $dd00
SID         = $d400
CHROUT      = $ffd2
STOP_SCAN   = $ffe1
PLAYER_MIN  = 24
PLAYER_MAX  = 232
PLAYER_Y    = 225
SHOT_HIDE   = 250
ENEMY_COUNT = 3
entry:
    jsr save_host
    jsr prepare_sprites
    jsr install_irq
    jsr new_game
main_loop:
    lda frame_flag
    beq main_loop
    dec frame_flag
!ifdef TEST {
    jsr autopilot
}
    jsr STOP_SCAN
    beq exit_game
    lda game_state
    beq @playing
    jsr wait_restart
    jmp main_loop
@playing:
    jsr read_joystick
    jsr update_player_shot
    jsr update_formation
    jsr update_enemy_shot
    jsr check_collisions
    lda game_state          ; the last life went in this frame: leave the sprites off
    bne +                   ; (game_over switched them off for the game-over text)
    jsr draw_objects
+
    jsr draw_hud
    jmp main_loop
exit_game:
    jsr remove_irq
    jsr silence_sid
    lda #0
    sta VIC_SPR_EN
    lda #$93
    jsr CHROUT
    lda old_vic_mem
    sta VIC_MEM
    lda old_cia2_porta
    sta CIA2_PORTA
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_msgflg
    sta $9d
    rts
save_host:
    lda VIC_MEM
    sta old_vic_mem
    lda CIA2_PORTA
    sta old_cia2_porta
    and #$fc
    ora #$03
    sta CIA2_PORTA
    lda #$14
    sta VIC_MEM
    lda VIC_BORDER
    sta old_border
    lda VIC_BG
    sta old_background
    lda $9d
    sta old_msgflg
    lda #0
    sta $9d
    rts
install_irq:
    sei
    lda $0314
    sta old_irq
    lda $0315
    sta old_irq+1
    lda VIC_MASK
    sta old_vic_mask
    lda VIC_RASTER
    sta old_raster
    lda VIC_CTRL1
    sta old_ctrl1
    and #$7f
    sta VIC_CTRL1
    lda #250
    sta VIC_RASTER
    lda #<raster_irq
    sta $0314
    lda #>raster_irq
    sta $0315
    lda VIC_MASK
    ora #1
    sta VIC_MASK
    lda #1
    sta VIC_IRQ
    cli
    rts
remove_irq:
    sei
    lda old_irq
    sta $0314
    lda old_irq+1
    sta $0315
    lda old_vic_mask
    sta VIC_MASK
    lda old_raster
    sta VIC_RASTER
    lda old_ctrl1
    sta VIC_CTRL1
    lda #1
    sta VIC_IRQ
    cli
    rts
raster_irq:
    lda VIC_IRQ
    and #1
    beq @chain
    lda #1
    sta VIC_IRQ
    inc frame_flag
    lda sound_timer
    beq @done
    dec sound_timer
    bne @done
    lda #$80                ; gate off, same waveform: the release keeps its sound
    sta SID+4
@done:
    jmp $ea81               ; raster interrupt: restore Y, X, A and RTI; no KERNAL work
@chain:
    jmp (old_irq)           ; the CIA timer's interrupt: the KERNAL's usual 60 Hz work
new_game:
    lda #3
    sta lives
    lda #0
    sta score_lo
    sta score_hi
    sta wave
    sta game_state
    lda #3
    sta movement_divisor
    jsr prepare_screen
    jsr reset_player
    jsr spawn_wave
    rts
prepare_screen:
    lda #$93
    jsr CHROUT
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    ldx #0
@color:
    lda #1
    sta COLOR_RAM,x
    sta COLOR_RAM+$100,x
    sta COLOR_RAM+$200,x
    sta COLOR_RAM+$300,x
    inx
    bne @color
    ldx #0
@title:
    lda title_text,x
    beq @done
    sta SCREEN,x
    inx
    bne @title
@done:
    rts
reset_player:
    lda #128
    sta player_x
    lda #0
    sta player_shot_active
    sta enemy_shot_active
    sta fire_latch
    lda #SHOT_HIDE
    sta $d009
    sta $d00b
    rts
spawn_wave:
    inc wave
    lda wave
    cmp #10
    bcc @wave_ok
    lda #1
    sta wave
@wave_ok:
    lda #3
    sta movement_divisor
    lda wave
    cmp #4
    bcc @speed_ok
    lda #2
    sta movement_divisor
    lda wave
    cmp #7
    bcc @speed_ok
    lda #1
    sta movement_divisor
@speed_ok:
    jsr reset_formation
    rts
reset_formation:
    lda #1
    sta formation_dir
    lda #0
    sta formation_tick
    sta formation_phase
    sta shooter_index
    sta enemy_shot_active
    lda #64
    sta enemy_x
    lda #128
    sta enemy_x+1
    lda #192
    sta enemy_x+2
    ldx #0
@enemy:
    lda #70
    sta enemy_y,x
    lda #1
    sta enemy_alive,x
    inx
    cpx #ENEMY_COUNT
    bne @enemy
    rts
read_joystick:
    lda JOY2
    sta joy_state
    and #%00000100
    bne @right
    lda player_x
    cmp #PLAYER_MIN
    beq @right
    dec player_x
    dec player_x
@right:
    lda joy_state
    and #%00001000
    bne @fire
    lda player_x
    cmp #PLAYER_MAX
    beq @fire
    inc player_x
    inc player_x
@fire:
    lda joy_state
    and #%00010000
    bne @released
    lda fire_latch
    bne @done
    lda #1
    sta fire_latch
    lda player_shot_active
    bne @done
    lda #1
    sta player_shot_active
    lda player_x
    sta player_shot_x
    lda #PLAYER_Y-12
    sta player_shot_y
    lda #1
    jsr start_sound
@done:
    rts
@released:
    lda #0
    sta fire_latch
    rts
update_player_shot:
    lda player_shot_active
    beq @done
    lda player_shot_y
    sec
    sbc #4
    sta player_shot_y
    cmp #45
    bcs @done
    lda #0
    sta player_shot_active
@done:
    rts
update_formation:
    inc formation_tick
    lda formation_tick
    cmp movement_divisor
    bcc @done
    lda #0
    sta formation_tick
    lda formation_dir
    bmi @left
    ldx #0
@move_right:
    inc enemy_x,x
    inc enemy_x,x
    inx
    cpx #ENEMY_COUNT
    bne @move_right
    lda enemy_x+2
    cmp #224
    bcc @shot
    lda #$ff
    sta formation_dir
    jsr drop_formation
    jmp @done
@left:
    ldx #0
@move_left:
    dec enemy_x,x
    dec enemy_x,x
    inx
    cpx #ENEMY_COUNT
    bne @move_left
    lda enemy_x
    cmp #32
    bcs @shot
    lda #1
    sta formation_dir
    jsr drop_formation
    jmp @done
@shot:
    inc formation_phase
    lda formation_phase
    and #$1f
    bne @done
    jsr launch_enemy_shot
@done:
    rts
drop_formation:
    ldx #0
@drop:
    lda enemy_y,x
    clc
    adc #8
    sta enemy_y,x
    cmp #205
    bcc @next
    jsr lose_life
    rts
@next:
    inx
    cpx #ENEMY_COUNT
    bne @drop
    rts
launch_enemy_shot:
    lda enemy_shot_active
    bne @done
    ldy #ENEMY_COUNT
@find:
    ldx shooter_index
    inx
    cpx #ENEMY_COUNT
    bcc @store
    ldx #0
@store:
    stx shooter_index
    lda enemy_alive,x
    bne @launch
    dey
    bne @find
    rts
@launch:
    lda enemy_x,x
    sta enemy_shot_x
    lda enemy_y,x
    clc
    adc #12
    sta enemy_shot_y
    lda #1
    sta enemy_shot_active
@done:
    rts
update_enemy_shot:
    lda enemy_shot_active
    beq @done
    lda enemy_shot_y
    clc
    adc #3
    sta enemy_shot_y
    cmp #238
    bcc @done
    lda #0
    sta enemy_shot_active
@done:
    rts
check_collisions:
    lda player_shot_active
    beq @enemy_shot
    ldx #0
@scan_enemy:
    lda enemy_alive,x
    beq @next_enemy
    lda player_shot_y
    sec
    sbc enemy_y,x
    jsr absolute_a
    cmp #12
    bcs @next_enemy
    lda player_shot_x
    sec
    sbc enemy_x,x
    jsr absolute_a
    cmp #16
    bcs @next_enemy
    lda #0
    sta enemy_alive,x
    sta player_shot_active
    jsr add_score
    lda #2
    jsr start_sound
    jsr count_enemies
    rts
@next_enemy:
    inx
    cpx #ENEMY_COUNT
    bne @scan_enemy
@enemy_shot:
    lda enemy_shot_active
    beq @done
    lda enemy_shot_y
    sec
    sbc #PLAYER_Y
    jsr absolute_a
    cmp #12
    bcs @done
    lda enemy_shot_x
    sec
    sbc player_x
    jsr absolute_a
    cmp #14
    bcs @done
    jsr lose_life
@done:
    rts
absolute_a:
    bpl @positive
    eor #$ff
    clc
    adc #1
@positive:
    rts
count_enemies:
    lda enemy_alive
    ora enemy_alive+1
    ora enemy_alive+2
    bne @done
    jsr spawn_wave
@done:
    rts
lose_life:
    lda #0
    sta enemy_shot_active
    sta player_shot_active
    dec lives
    lda #3
    jsr start_sound
    lda lives
    beq game_over
    jsr reset_player
    jsr reset_formation
    rts
game_over:
    lda #1
    sta game_state
    lda #0
    sta VIC_SPR_EN
    ldx #0
@copy:
    lda game_over_text,x
    beq @done
    sta SCREEN+12*40+9,x
    inx
    bne @copy
@done:
    rts
wait_restart:
    lda JOY2
    and #%00010000
    bne @released
    lda fire_latch
    bne @done
    lda #1
    sta fire_latch
    jsr new_game
    rts
@released:
    lda #0
    sta fire_latch
@done:
    rts
add_score:
    sed
    clc
    lda score_lo
    adc #$10
    sta score_lo
    lda score_hi
    adc #0
    sta score_hi
    cld
    rts
draw_objects:
    lda #%00111111
    sta VIC_SPR_EN
    lda #0
    sta VIC_X_MSB
    lda player_x
    sta $d000
    lda #PLAYER_Y
    sta $d001
    ldx #0
@enemies:
    txa
    asl
    tay
    lda enemy_x,x
    sta $d002,y
    lda enemy_y,x
    sta $d003,y
    lda enemy_alive,x
    bne @next
    lda #SHOT_HIDE
    sta $d003,y
@next:
    inx
    cpx #ENEMY_COUNT
    bne @enemies
    lda player_shot_x
    sta $d008
    lda player_shot_y
    ldx player_shot_active
    bne @player_visible
    lda #SHOT_HIDE
@player_visible:
    sta $d009
    lda enemy_shot_x
    sta $d00a
    lda enemy_shot_y
    ldx enemy_shot_active
    bne @enemy_visible
    lda #SHOT_HIDE
@enemy_visible:
    sta $d00b
    rts
draw_hud:
    lda score_hi
    ldx #7
    jsr draw_bcd
    lda score_lo
    ldx #9
    jsr draw_bcd
    lda lives
    clc
    adc #$30
    sta SCREEN+24
    lda wave
    clc
    adc #$30
    sta SCREEN+36
    rts
draw_bcd:
    pha
    lsr
    lsr
    lsr
    lsr
    clc
    adc #$30
    sta SCREEN,x
    pla
    and #$0f
    clc
    adc #$30
    sta SCREEN+1,x
    rts
start_sound:
    tax
    lda #$0f                ; master volume: 0 after power-on, nothing is audible without it
    sta SID+24
    lda sound_freq_lo-1,x
    sta SID
    lda sound_freq_hi-1,x
    sta SID+1
    lda #$08
    sta SID+5
    lda #$a8
    sta SID+6
    lda #$81
    sta SID+4
    lda sound_length-1,x
    sta sound_timer
    rts
silence_sid:
    lda #0
    ldx #24
@clear:
    sta SID,x
    dex
    bpl @clear
    rts
prepare_sprites:
    lda #$38
    sta SPR_PTR
    lda #$39
    sta SPR_PTR+1
    sta SPR_PTR+2
    sta SPR_PTR+3
    lda #$3a
    sta SPR_PTR+4
    sta SPR_PTR+5
    lda #$0d
    sta $d027
    lda #$07
    sta $d028
    sta $d029
    sta $d02a
    lda #$01
    sta $d02b
    lda #$02
    sta $d02c
    rts
title_text:
    !scr "score: 0000      lives: 3     wave: 1",0
game_over_text:
    !scr "game over - fire to restart",0
sound_freq_lo:
    !byte $00,$00,$00
sound_freq_hi:
    !byte $18,$30,$08
sound_length:
    !byte 4,8,18
movement_divisor:
    !byte 3
old_irq:            !word 0
old_vic_mask:       !byte 0
old_raster:         !byte 0
old_ctrl1:          !byte 0
old_vic_mem:        !byte 0
old_cia2_porta:     !byte 0
old_border:         !byte 0
old_background:     !byte 0
old_msgflg:         !byte 0
test_joy:           !byte $ff
!ifdef TEST {
; Test only: an autopilot that plays through the joystick byte. It walks under the first
; living enemy and fires in bursts; after a game over it presses fire to restart.
autopilot:
    inc ap_counter
    lda game_state
    beq ap_play
    lda ap_counter          ; game over: fire for 8 frames out of 128
    and #$78
    bne ap_idle
    lda #$ef
    sta test_joy
    rts
ap_idle:
    lda #$ff
    sta test_joy
    rts
ap_play:
    ldx #0
-   lda enemy_alive,x
    bne +
    inx
    cpx #ENEMY_COUNT
    bne -
    ldx #0
+   lda #$ff
    sta ap_joy
    lda player_x
    cmp enemy_x,x
    beq ap_fire
    bcs ap_left
    lda #$f7                ; right
    sta ap_joy
    jmp ap_fire
ap_left:
    lda #$fb                ; left
    sta ap_joy
ap_fire:
    lda ap_counter          ; fire 8 frames, release 8 frames
    and #8
    beq +
    lda ap_joy
    and #$ef
    sta ap_joy
+   lda ap_joy
    sta test_joy
    rts
ap_counter: !byte 0
ap_joy:     !byte $ff
}
frame_flag:         !byte 0
sound_timer:        !byte 0
joy_state:          !byte 0
fire_latch:         !byte 0
game_state:         !byte 0
lives:              !byte 0
wave:               !byte 0
score_lo:           !byte 0
score_hi:           !byte 0
player_x:           !byte 0
player_shot_x:      !byte 0
player_shot_y:      !byte 0
player_shot_active: !byte 0
enemy_shot_x:       !byte 0
enemy_shot_y:       !byte 0
enemy_shot_active:  !byte 0
enemy_x:            !byte 0,0,0
enemy_y:            !byte 0,0,0
enemy_alive:        !byte 0,0,0
formation_dir:      !byte 0
formation_tick:     !byte 0
formation_phase:    !byte 0
shooter_index:      !byte 0
* = SPR_BASE
    !byte 0,$18,0, 0,$18,0, 0,$3c,0, 0,$3c,0
    !byte 0,$7e,0, 0,$7e,0, 0,$ff,0, 0,$db,0
    !byte 0,$ff,0, 0,$7e,0, 0,$3c,0, 0,$18,0
    !byte 0,$3c,0, 0,$7e,0, 0,$ff,0, 0,$ff,0
    !byte 0,$db,0, 0,$99,0, 0,$18,0, 0,$18,0, 0,$18,0
    !byte 0
    !byte 0,$3c,0, 0,$7e,0, 0,$ff,0, 0,$db,0
    !byte 0,$ff,0, 0,$7e,0, 0,$24,0, 0,$5a,0
    !byte 0,$a5,0, 0,$81,0, 0,$42,0, 0,$24,0
    !byte 0,$5a,0, 0,$a5,0, 0,$81,0, 0,$42,0
    !byte 0,$24,0, 0,$18,0, 0,$24,0, 0,$42,0, 0,$81,0
    !byte 0
    !byte 0,$18,0, 0,$18,0, 0,$18,0, 0,$18,0
    !byte 0,$18,0, 0,$18,0, 0,$18,0, 0,$18,0
    !byte 0,$18,0, 0,$18,0, 0,$18,0, 0,$18,0
    !byte 0,$18,0, 0,$18,0, 0,$18,0, 0,$18,0
    !byte 0,$18,0, 0,$18,0, 0,$18,0, 0,$18,0, 0,$18,0
    !byte 0
