!cpu 6510
!to "build/chapter02.prg", cbm
!source "src/constants.asm"

* = $c000
start:
    lda #COLOR_YELLOW
    sta BORDER
    lda #COLOR_BLACK
    sta BACKGROUND
    rts
