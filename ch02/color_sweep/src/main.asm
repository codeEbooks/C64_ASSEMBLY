!cpu 6510
!to "build/sweep.prg", cbm
!source "src/constants.asm"

* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20       ; token SYS and a space
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

start:
    ldx #$00
color_loop:
    stx BORDER          ; X is the color: 0..15
    jsr delay
    inx
    cpx #$10
    bne color_loop

    lda #FINAL_BORDER
    sta BORDER
    lda #FINAL_BACKGROUND
    sta BACKGROUND
    rts

delay:                  ; keeps X; uses A and Y
    lda #$08
delay_outer:
    ldy #$00
delay_inner:
    dey
    bne delay_inner
    sec
    sbc #$01
    bne delay_outer
    rts
