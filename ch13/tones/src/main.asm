!cpu 6510
!to "build/tones.prg", cbm
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

; three triangle tones, one second (50 frames) each, on voice 1
start:
    sei
    lda #15
    sta $d418               ; volume 15, no filter
    lda #$00
    sta $d405               ; attack 0, decay 0
    lda #$f0
    sta $d406               ; sustain 15, release 0
    ldx #0
next:
    lda freq_lo,x
    sta $d400
    lda freq_hi,x
    sta $d401
    lda #$11                ; triangle + gate
    sta $d404
    ldy #50
frame:
-   bit $d011               ; wait for one frame: line 256+ ...
    bpl -
-   bit $d011               ; ... then line 0
    bmi -
    dey
    bne frame
    inx
    cpx #3
    bne next
    lda #$10                ; gate off
    sta $d404
    cli
    rts
freq_lo: !byte $45,$00,$00
freq_hi: !byte $1d,$18,$30
