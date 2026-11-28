!cpu 6510
!to "build/chapter02.prg", cbm

BORDER     = $d020
BACKGROUND = $d021

* = $c000

start:
    lda #$07        ; yellow
    sta BORDER
    lda #$00        ; black
    sta BACKGROUND
    rts
