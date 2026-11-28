!cpu 6510
!to "build/broken.prg", cbm
!source "src/constants.asm"

* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

start:
    cld
    lda #$e8                ; score = $12E8
    sta score_lo
    lda #$12
    sta score_hi
    lda #ALIVE|SHIELD|POWER ; = %00000111
    sta player_bits
    jsr add_score
    jsr draw_labels
    ldx #SCORE_X
    lda score_hi
    jsr draw_hex_byte
    lda score_lo
    jsr draw_hex_byte
    ldx #FLAGS_X
    lda player_bits
    jsr draw_bits
    rts

; score = score + $0125
add_score:
    clc
    lda score_lo
    adc #$25
    sta score_lo
    lda score_hi
    clc                     ; BUG: throws away the carry of the low byte
    adc #$01
    sta score_hi
    rts

draw_labels:
    ldx #0
label_loop:
    lda hud_chars,x
    sta SCREEN,x
    lda #1                  ; white
    sta COLOR_RAM,x
    inx
    cpx #HUD_LEN
    bne label_loop
    rts

; in: A=byte, X=screen column.  out: X+2.  clobbers A, Y
draw_hex_byte:
    pha
    lsr
    lsr
    lsr
    lsr
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    pla
    and #$0f
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    rts

; in: A=flags, X=screen column.  out: X+8.  clobbers A, Y, C
draw_bits:
    sta bit_work
    ldy #8
bit_loop:
    asl bit_work            ; next bit, most significant first, into C
    lda #$30                ; screen code of 0
    bcc bit_is_zero
    lda #$31                ; screen code of 1
bit_is_zero:
    sta SCREEN,x
    inx
    dey
    bne bit_loop
    rts

hud_chars:                  ; "score:0000 flags:00000000" as screen codes
    !scr "score:0000 flags:00000000"
hex_chars:
    !scr "0123456789abcdef"
score_lo:    !byte 0
score_hi:    !byte 0
player_bits: !byte 0
bit_work:    !byte 0
