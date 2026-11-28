!cpu 6510
!to "build/dma.prg", cbm
!ifndef SPRITES { SPRITES = 1 }
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

; A 17-cycle loop runs with interrupts off and the screen blanked (no
; badlines).  SPRITES sprites are enabled on lines 100-120; VICE logs
; every pass, so a longer gap is a pass that lost cycles to sprite DMA.
start:
    sei
    lda $d011
    and #%11101111
    sta $d011
    ldx #7
-   lda #100
    sta $d001,x             ; Y of sprites 0-3 (odd registers)
    sta $d000,x             ; X of the same sprites: harmless here
    dex
    dex
    bpl -
    ldx #7
-   lda #100
    sta $d008,x             ; sprites 4-7
    sta $d009,x
    dex
    dex
    bpl -
    lda #(1 << SPRITES) - 1
    sta $d015
-   bit $d011               ; let one whole frame pass with DEN=0:
    bpl -                   ; wait for line 256+ ...
-   bit $d011
    bmi -                   ; ... then for line 0
-   lda $d012               ; start on line 90
    cmp #90
    bne -
count:
    inc counter             ; 6
    lda $d012               ; 4
    cmp #130                ; 2
    bne count               ; 3 -> 15 cycles per pass
    lda #0
    sta $d015
    lda $d011
    ora #%00010000
    sta $d011
    cli
    rts
counter: !byte 0
