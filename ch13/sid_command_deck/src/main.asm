!cpu 6510
!to "build/sid_command_deck.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

SID         = $d400
!ifdef TEST {
JOY2        = test_joy
} else {
JOY2        = $dc00
}
IRQ_VECTOR  = $0314
KERNAL_IRQ  = $ea31
KERNAL_EXIT = $ea81
CHROUT      = $ffd2
STOP        = $ffe1
FRAME_LINE  = 250

IDLE    = 0
KEY_OFF = 1
PLAYING = 2
RELEASE = 3

TRIANGLE = $10
SAW      = $20
PULSE    = $40
NOISE    = $80
GATE     = $01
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

    jsr silence_sid
    lda #0
    sta mailbox
    sta old_joy
    ldx #2
@clear_voices:
    sta v_state,x
    sta v_priority,x
    sta v_control,x
    dex
    bpl @clear_voices

    lda old_d011
    and #$7f
    sta $d011
    lda #FRAME_LINE
    sta $d012
    lda #<irq
    sta IRQ_VECTOR
    lda #>irq
    sta IRQ_VECTOR+1
    lda #1
    sta $d019
    sta $d01a
    cli
    jsr print_panel

main:
    jsr read_controls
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
    jsr silence_sid
    cli
    lda #147
    jsr CHROUT
    ldx #0
@bye:
    lda bye_text,x
    beq @done
    jsr CHROUT
    inx
    bne @bye
@done:
    rts
irq:
    lda $d019
    and #1
    beq @other
    lda #1
    sta $d019
!ifdef TEST {
    ldx tick              ; one script byte per frame
    lda script,x
    sta test_joy
    inc tick
}
    jsr audio_tick
    jmp KERNAL_EXIT
@other:
    jmp KERNAL_IRQ

audio_tick:
    jsr consume_mailbox
    ldx #0
@voice:
    jsr service_voice
    inx
    cpx #3
    bne @voice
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
read_controls:
    lda JOY2
    eor #$ff
    and #$1f
    sta joy_now
    lda old_joy
    eor #$ff
    and joy_now
    sta new_press
    lda joy_now
    sta old_joy

    lda new_press
    and #$10
    bne @fire
    lda new_press
    and #$02
    bne @down
    lda new_press
    and #$04
    bne @left
    lda new_press
    and #$08
    bne @right
    lda new_press
    and #$01
    bne @up
    rts
@fire:  lda #5
    bne post_event
@down:  lda #4
    bne post_event
@left:  lda #2
    bne post_event
@right: lda #3
    bne post_event
@up:    lda #1
post_event:
    ldx mailbox
    bne @full
    sta mailbox
@full:
    rts

consume_mailbox:
    lda mailbox
    bne @take
    rts
@take:
    tax
    dex
    stx event_index
    lda #0
    sta mailbox

    lda preset_voice,x
    sta voice_index
    tay
    lda preset_priority,x
    cmp v_priority,y
    bcc @none
    sta v_priority,y

    lda v_control,y
    and #$fe
    sta v_control,y
    sta temp
    ldx voice_index
    lda voice_offsets,x
    tax
    lda temp
    sta SID+4,x
    ldx event_index
    ldy voice_index
    lda preset_freq_lo,x
    sta v_freq_lo,y
    lda preset_freq_hi,x
    sta v_freq_hi,y
    lda preset_pw_lo,x
    sta v_pw_lo,y
    lda preset_pw_hi,x
    sta v_pw_hi,y
    lda preset_ad,x
    sta v_ad,y
    lda preset_sr,x
    sta v_sr,y
    lda preset_control,x
    sta v_control,y
    lda preset_hold,x
    sta v_timer,y
    lda preset_release,x
    sta v_release,y
    lda preset_delta_lo,x
    sta v_delta_lo,y
    lda preset_delta_hi,x
    sta v_delta_hi,y
    lda #1
    sta v_delay,y
    lda #KEY_OFF
    sta v_state,y
    cpx #3
    bne @none
    jsr start_filter
@none:
    rts
service_voice:
    lda v_state,x
    beq @done
    cmp #KEY_OFF
    beq key_on
    cmp #PLAYING
    beq play_voice
    jmp release_voice
@done:
    rts

key_on:
    dec v_delay,x
    bne key_on_done
    ldy voice_offsets,x
    lda v_freq_lo,x
    sta SID+0,y
    lda v_freq_hi,x
    sta SID+1,y
    lda v_pw_lo,x
    sta SID+2,y
    lda v_pw_hi,x
    and #$0f
    sta SID+3,y
    lda v_ad,x
    sta SID+5,y
    lda v_sr,x
    sta SID+6,y
    lda v_control,x
    and #$fe
    sta SID+4,y
    ora #GATE
    sta v_control,x
    sta SID+4,y
    lda #PLAYING
    sta v_state,x
key_on_done:
    rts
play_voice:
    clc
    lda v_freq_lo,x
    adc v_delta_lo,x
    sta v_freq_lo,x
    lda v_freq_hi,x
    adc v_delta_hi,x
    sta v_freq_hi,x
    ldy voice_offsets,x
    lda v_freq_lo,x
    sta SID+0,y
    lda v_freq_hi,x
    sta SID+1,y
    dec v_timer,x
    bne @done
    lda v_control,x
    and #$fe
    sta v_control,x
    sta SID+4,y
    lda v_release,x
    sta v_timer,x
    lda #RELEASE
    sta v_state,x
@done:
    rts

release_voice:
    dec v_timer,x
    bne @done
    lda #IDLE
    sta v_state,x
    lda #0
    sta v_priority,x
    cpx #2
    bne @done
    jsr stop_filter
@done:
    rts
start_filter:
    lda #0
    sta SID+$15
    lda #$28
    sta SID+$16
    lda #$84
    sta SID+$17
    lda #$1f
    sta SID+$18
    rts

stop_filter:
    lda #0
    sta SID+$15
    sta SID+$16
    sta SID+$17
    lda #$0f
    sta SID+$18
    rts

print_panel:
    lda #147
    jsr CHROUT
    ldx #0
@text:
    lda title_text,x
    beq @done
    jsr CHROUT
    inx
    bne @text
@done:
    rts
voice_offsets:
!byte 0,7,14

preset_voice:
!byte 0,1,1,2,0
preset_priority:
!byte 1,2,1,3,3
preset_freq_lo:
!byte $00,$00,$00,$00,$00
preset_freq_hi:
!byte $18,$60,$12,$24,$30
preset_pw_lo:
!byte $00,$00,$00,$00,$00
preset_pw_hi:
!byte $08,$08,$04,$08,$08
preset_ad:
!byte $02,$01,$14,$03,$02
preset_sr:
!byte $81,$62,$a3,$84,$83
preset_control:
!byte TRIANGLE,SAW,PULSE,NOISE,TRIANGLE
preset_hold:
!byte 8,14,10,18,12
preset_release:
!byte 4,6,4,10,6
preset_delta_lo:
!byte $80,$00,$00,$a0,$c0
preset_delta_hi:
!byte $00,$fe,$00,$ff,$ff
tick:        !byte 0
test_joy:    !byte $ff
!ifdef TEST {
script:                     ; one byte per frame (50 per second)
    !fill 25, $ff
    !byte $ef, $ef          ; fire  -> bell
    !fill 48, $ff
    !byte $f7, $f7          ; right -> pulse
    !fill 48, $ff
    !byte $fe, $fe          ; up    -> pickup
    !fill 48, $ff
    !byte $fb, $fb          ; left  -> laser
    !fill 48, $ff
    !byte $fd, $fd          ; down  -> filtered noise
    !fill 29, $ff
}
mailbox:     !byte 0
old_joy:     !byte 0
joy_now:     !byte 0
new_press:   !byte 0
event_index: !byte 0
voice_index: !byte 0
temp:        !byte 0

v_state:     !fill 3,0
v_priority:  !fill 3,0
v_delay:     !fill 3,0
v_timer:     !fill 3,0
v_release:   !fill 3,0
v_control:   !fill 3,0
v_freq_lo:   !fill 3,0
v_freq_hi:   !fill 3,0
v_delta_lo:  !fill 3,0
v_delta_hi:  !fill 3,0
v_pw_lo:     !fill 3,0
v_pw_hi:     !fill 3,0
v_ad:        !fill 3,0
v_sr:        !fill 3,0

old_irq:   !word 0
old_d011:  !byte 0
old_d012:  !byte 0
old_d01a:  !byte 0

title_text:
!text "SID COMMAND DECK",13
!text "UP PICKUP  LEFT LASER  RIGHT PULSE",13
!text "DOWN FILTERED NOISE  FIRE BELL",13
!text "RUN/STOP EXITS",13,0
bye_text:
!text "SID RELEASED TO A SILENT BASELINE",13,0
