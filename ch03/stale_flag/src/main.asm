!cpu 6510
!to "build/stale.prg", cbm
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
    lda #<SCREEN
    sta SCREEN_PTR
    lda #>SCREEN
    sta SCREEN_PTR+1
    lda #<COLOR_RAM
    sta COLOR_PTR
    lda #>COLOR_RAM
    sta COLOR_PTR+1
    ldx #$00            ; X: which table entry
    ldy #$00            ; Y: offset from both pointers
draw_loop:
    lda strip_chars,x
    sta (SCREEN_PTR),y
    lda strip_colors,x
    sta (COLOR_PTR),y
    inx
    iny
    cpx #STRIP_LEN
    lda #$20            ; BUG: LDA now produces Z for BNE
    bne draw_loop

    lda #$00
    sta BORDER
    lda #$06
    sta BACKGROUND
    rts

strip_chars:            ; screen codes: $30-$39 digits, $01-$06 A-F
    !byte $30,$31,$32,$33,$34,$35,$36,$37
    !byte $38,$39,$01,$02,$03,$04,$05,$06
strip_colors:           ; every color once, lightest print first (Table 1.5)
    !byte $01,$07,$0d,$0f,$03,$0a,$05,$0c
    !byte $0e,$08,$04,$0b,$02,$09,$06,$00
