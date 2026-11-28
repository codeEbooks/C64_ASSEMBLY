!cpu 6510
!to "build/autorun.prg", cbm

BORDER     = $d020
BACKGROUND = $d021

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
    lda #$07
    sta BORDER
    lda #$00
    sta BACKGROUND
    rts
