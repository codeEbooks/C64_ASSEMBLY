!cpu 6510
!to "build/pattern_pilot.prg", cbm
* = $0801
!word basic_end
!word 10
!byte $9e
!text "2064"
!byte 0
basic_end: !word 0
* = $0810

SID         = $d400
JOY2        = $dc00
PAL_FLAG    = $02a6
IRQ_VECTOR  = $0314
KERNAL_IRQ  = $ea31
KERNAL_EXIT = $ea81
CHROUT      = $ffd2
STOP        = $ffe1
FRAME_LINE  = 250
LOGICAL_HZ  = 50
ROWS        = 16
SPEED_INIT  = 6

IDLE    = 0
KEY_OFF = 1
PLAYING = 2
REST    = 0
TIE     = $ff
GATE    = $01

zp_note = $fb
zp_pat  = $fd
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
    ldx #3
@save_zp:
    lda zp_note,x
    sta old_zp,x
    dex
    bpl @save_zp

    jsr silence_sid
    jsr select_standard
    jsr init_music
    jsr print_panel
    jsr install_irq
    cli
main:
    jsr STOP
    beq quit
    jsr read_controls
    jmp main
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
    ldx #3
@restore_zp:
    lda old_zp,x
    sta zp_note,x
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
    lda #<pal_note_lo
    sta zp_note
    lda #>pal_note_lo
    sta zp_note+1
    lda #<pal_note_hi
    sta note_hi_ptr
    lda #>pal_note_hi
    sta note_hi_ptr+1
    rts
@ntsc:
    lda #60
    sta frame_hz
    lda #<ntsc_note_lo
    sta zp_note
    lda #>ntsc_note_lo
    sta zp_note+1
    lda #<ntsc_note_hi
    sta note_hi_ptr
    lda #>ntsc_note_hi
    sta note_hi_ptr+1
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
    lda phase
    clc
    adc #LOGICAL_HZ
    sta phase
    cmp frame_hz
    bcc @exit
    sbc frame_hz
    sta phase
    jsr music_tick
@exit:
    jmp KERNAL_EXIT
@other:
    jmp KERNAL_IRQ

init_music:
    lda #0
    sta phase
    sta order_pos
    sta row_index
    sta row_offset
    sta sfx_mailbox
    sta sfx_owner
    sta sfx_timer
    lda #SPEED_INIT
    sta speed
    lda #1
    sta tick_left
    ldx #2
@clear_voice:
    lda #0
    sta v_state,x
    sta v_control,x
    sta v_fx,x
    sta v_fx_phase,x
    dex
    bpl @clear_voice
    lda JOY2
    sta old_joy
    jsr load_order
    lda #$0f
    sta SID+$18
    rts

music_tick:
    jsr consume_sfx
    jsr service_voices
    jsr update_sfx_lease
    dec tick_left
    bne @done
    lda speed
    sta tick_left
    jsr fetch_rows
    jsr advance_row
@done:
    rts

service_voices:
    ldx #0
@voice:
    jsr service_voice
    inx
    cpx #3
    bne @voice
    rts

service_voice:
    lda v_state,x
    cmp #KEY_OFF
    bne @not_key_off
    jmp key_on_voice
@not_key_off:
    cmp #PLAYING
    bne @done
    jmp apply_effect
@done:
    rts
fetch_rows:
    ldx #0
@voice:
    cpx #2
    bne @read
    lda sfx_owner
    bne @next
@read:
    lda pat_lo,x
    sta zp_pat
    lda pat_hi,x
    sta zp_pat+1
    ldy row_offset
    lda (zp_pat),y
    sta row_note
    iny
    lda (zp_pat),y
    sta row_inst
    iny
    lda (zp_pat),y
    sta row_fx
    jsr decode_row
@next:
    inx
    cpx #3
    bne @voice
    rts

decode_row:
    lda row_note
    cmp #TIE
    beq @tie
    cmp #REST
    beq gate_off_voice
    sta v_pending,x
    lda row_inst
    sta v_inst,x
    lda row_fx
    sta v_fx,x
    lda #0
    sta v_fx_phase,x
    lda #KEY_OFF
    sta v_state,x
    jmp clear_gate
@tie:
    lda row_fx
    sta v_fx,x
    rts

gate_off_voice:
    lda #IDLE
    sta v_state,x
clear_gate:
    lda v_control,x
    and #$fe
    sta v_control,x
    ldy voice_offsets,x
    sta SID+4,y
    rts

advance_row:
    inc row_index
    lda row_offset
    clc
    adc #3
    sta row_offset
    lda row_index
    cmp #ROWS
    bne @done
    lda #0
    sta row_index
    sta row_offset
    inc order_pos
    jsr load_order
@done:
    rts
load_order:
    ldy order_pos
    lda order_list,y
    cmp #$ff
    bne @have
    lda #0
    sta order_pos
    tay
    lda order_list,y
@have:
    tax
    lda pat_v1_lo,x
    sta pat_lo
    lda pat_v1_hi,x
    sta pat_hi
    lda pat_v2_lo,x
    sta pat_lo+1
    lda pat_v2_hi,x
    sta pat_hi+1
    lda pat_v3_lo,x
    sta pat_lo+2
    lda pat_v3_hi,x
    sta pat_hi+2
    rts

key_on_voice:
    ldy v_inst,x
    lda inst_pw_lo,y
    sta v_pw_lo,x
    lda inst_pw_hi,y
    sta v_pw_hi,x
    lda inst_ad,y
    sta v_ad,x
    lda inst_sr,y
    sta v_sr,x
    lda inst_wave,y
    sta v_control,x
    lda v_pending,x
    sta v_note,x
    jsr commit_note
    ldy voice_offsets,x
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
    ora #GATE
    sta v_control,x
    sta SID+4,y
    lda #PLAYING
    sta v_state,x
key_on_done:
    rts

commit_note:
    tay
    dey
    lda (zp_note),y
    sta temp_lo
    lda note_hi_ptr
    sta zp_pat
    lda note_hi_ptr+1
    sta zp_pat+1
    lda (zp_pat),y
    sta temp_hi
    ldy voice_offsets,x
    lda temp_lo
    sta SID+0,y
    lda temp_hi
    sta SID+1,y
    rts

apply_effect:
    lda v_fx,x
    cmp #1
    beq arpeggio_major
    cmp #2
    beq arpeggio_minor
    cmp #3
    beq pulse_sweep
    rts

arpeggio_major:
    lda #<arp_major
    sta zp_pat
    lda #>arp_major
    sta zp_pat+1
    jmp arpeggio
arpeggio_minor:
    lda #<arp_minor
    sta zp_pat
    lda #>arp_minor
    sta zp_pat+1
arpeggio:
    ldy v_fx_phase,x
    lda (zp_pat),y
    clc
    adc v_note,x
    jsr commit_note
    inc v_fx_phase,x
    lda v_fx_phase,x
    cmp #3
    bne @done
    lda #0
    sta v_fx_phase,x
@done:
    rts
pulse_sweep:
    lda v_pw_lo,x
    clc
    adc #8
    sta v_pw_lo,x
    lda v_pw_hi,x
    adc #0
    and #$0f
    cmp #$0e
    bcc @store
    lda #$04
    sta v_pw_hi,x
    lda #0
    sta v_pw_lo,x
    beq @commit
@store:
    sta v_pw_hi,x
@commit:
    ldy voice_offsets,x
    lda v_pw_lo,x
    sta SID+2,y
    lda v_pw_hi,x
    sta SID+3,y
    rts

consume_sfx:
    lda sfx_mailbox
    beq @done
    lda #0
    sta sfx_mailbox
    lda #1
    sta sfx_owner
    lda #12
    sta sfx_timer
    ldx #2
    lda #25
    sta v_pending,x
    lda #2
    sta v_inst,x
    lda #0
    sta v_fx,x
    lda #KEY_OFF
    sta v_state,x
    jsr clear_gate
@done:
    rts

update_sfx_lease:
    lda sfx_owner
    beq @done
    dec sfx_timer
    bne @done
    lda #0
    sta sfx_owner
    ldx #2
    jsr gate_off_voice
@done:
    rts

read_controls:
    lda JOY2
    and #$10
    bne @save
    lda old_joy
    and #$10
    beq @save
    lda sfx_mailbox
    bne @save
    lda #1
    sta sfx_mailbox
@save:
    lda JOY2
    sta old_joy
    rts
silence_sid:
    lda #0
    ldx #0
@clear:
    sta SID,x
    inx
    cpx #$19
    bne @clear
    lda #$0f
    sta SID+$18
    rts

print_panel:
    lda #147
    jsr CHROUT
    ldx #0
@text:
    lda panel_text,x
    beq @done
    jsr CHROUT
    inx
    bne @text
@done:
    rts

voice_offsets: !byte 0,7,14
arp_major:     !byte 0,4,7
arp_minor:     !byte 0,3,7

inst_wave: !byte $10,$40,$80
inst_ad:   !byte $24,$12,$02
inst_sr:   !byte $83,$a4,$83
inst_pw_lo:!byte $00,$00,$00
inst_pw_hi:!byte $08,$08,$08
order_list: !byte 0,1,$ff
pat_v1_lo: !byte <pat0_v1,<pat1_v1
pat_v1_hi: !byte >pat0_v1,>pat1_v1
pat_v2_lo: !byte <pat0_v2,<pat1_v2
pat_v2_hi: !byte >pat0_v2,>pat1_v2
pat_v3_lo: !byte <pat0_v3,<pat1_v3
pat_v3_hi: !byte >pat0_v3,>pat1_v3

pat0_v1:
!byte 1,0,0,TIE,0,0,TIE,0,0,TIE,0,0
!byte 8,0,0,TIE,0,0,TIE,0,0,TIE,0,0
!byte 10,0,0,TIE,0,0,TIE,0,0,TIE,0,0
!byte 6,0,0,TIE,0,0,TIE,0,0,TIE,0,0
pat0_v2:
!byte 13,1,1,TIE,0,1,15,1,0,TIE,0,0
!byte 17,1,0,TIE,0,0,20,1,2,TIE,0,2
!byte 18,1,0,TIE,0,0,17,1,3,TIE,0,3
!byte 15,1,0,TIE,0,0,13,1,1,TIE,0,1
pat0_v3:
!byte 25,2,0,REST,0,0,REST,0,0,REST,0,0
!byte 25,2,0,REST,0,0,25,2,0,REST,0,0
!byte 25,2,0,REST,0,0,REST,0,0,REST,0,0
!byte 25,2,0,REST,0,0,25,2,0,REST,0,0

pat1_v1:
!byte 6,0,0,TIE,0,0,TIE,0,0,TIE,0,0
!byte 10,0,0,TIE,0,0,TIE,0,0,TIE,0,0
!byte 8,0,0,TIE,0,0,TIE,0,0,TIE,0,0
!byte 1,0,0,TIE,0,0,TIE,0,0,TIE,0,0
pat1_v2:
!byte 20,1,2,TIE,0,2,18,1,0,TIE,0,0
!byte 17,1,3,TIE,0,3,15,1,0,TIE,0,0
!byte 13,1,1,TIE,0,1,15,1,0,TIE,0,0
!byte 17,1,0,TIE,0,0,13,1,1,TIE,0,1
pat1_v3:
!byte 25,2,0,REST,0,0,25,2,0,REST,0,0
!byte 25,2,0,REST,0,0,REST,0,0,REST,0,0
!byte 25,2,0,REST,0,0,25,2,0,REST,0,0
!byte 25,2,0,REST,0,0,REST,0,0,REST,0,0

pal_note_lo:
!byte $5a,$9c,$e2,$2d,$7b,$cf,$27,$85,$e8,$51,$c1,$37
!byte $b4,$38,$c4,$59,$f7,$9d,$4e,$0a,$d0,$a2,$81,$6d
!byte $67,$70,$89,$b2,$ed,$3b,$9c,$13,$a0,$45,$02,$da
pal_note_hi:
!byte $04,$04,$04,$05,$05,$05,$06,$06,$06,$07,$07,$08
!byte $08,$09,$09,$0a,$0a,$0b,$0c,$0d,$0d,$0e,$0f,$10
!byte $11,$12,$13,$14,$15,$17,$18,$1a,$1b,$1d,$1f,$20
ntsc_note_lo:
!byte $31,$71,$b4,$fc,$48,$98,$ed,$48,$a7,$0c,$78,$e9
!byte $62,$e2,$69,$f8,$90,$30,$db,$8f,$4e,$19,$f0,$d3
!byte $c4,$c3,$d1,$f0,$1f,$61,$b6,$1e,$9d,$32,$df,$a6
ntsc_note_hi:
!byte $04,$04,$04,$04,$05,$05,$05,$06,$06,$07,$07,$07
!byte $08,$08,$09,$09,$0a,$0b,$0b,$0c,$0d,$0e,$0e,$0f
!byte $10,$11,$12,$13,$15,$16,$17,$19,$1a,$1c,$1d,$1f
frame_hz:    !byte 0
phase:       !byte 0
speed:       !byte 0
tick_left:   !byte 0
order_pos:   !byte 0
row_index:   !byte 0
row_offset:  !byte 0
sfx_mailbox: !byte 0
sfx_owner:   !byte 0
sfx_timer:   !byte 0
old_joy:     !byte 0
row_note:    !byte 0
row_inst:    !byte 0
row_fx:      !byte 0
temp_lo:     !byte 0
temp_hi:     !byte 0
note_hi_ptr: !word 0
pat_lo:      !fill 3,0
pat_hi:      !fill 3,0

v_state:    !fill 3,0
v_note:     !fill 3,0
v_pending:  !fill 3,0
v_inst:     !fill 3,0
v_fx:       !fill 3,0
v_fx_phase: !fill 3,0
v_control:  !fill 3,0
v_pw_lo:    !fill 3,0
v_pw_hi:    !fill 3,0
v_ad:       !fill 3,0
v_sr:       !fill 3,0

old_irq:   !word 0
old_d011:  !byte 0
old_d012:  !byte 0
old_d01a:  !byte 0
old_zp:    !fill 4,0
panel_text:
!text "PATTERN PILOT",13
!text "3 VOICES / 2 PATTERNS",13
!text "50 HZ LOGICAL TICK",13
!text "FIRE STEALS VOICE 3",13
!text "RUN/STOP EXITS",13,0
