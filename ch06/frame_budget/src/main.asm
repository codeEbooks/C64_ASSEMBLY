!cpu 6510
!to "build/budget.prg", cbm
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

; Count how many 16-cycle loop passes fit between two raster interrupts,
; with the screen on (badlines) and off.  Only the raster IRQ is enabled.
FRAMES = 4

start:
    sei
    lda #$7f
    sta $dc0d               ; CIA 1: no timer interrupts during the test
    lda $dc0d               ; acknowledge anything pending
    lda #<irq
    sta $0314
    lda #>irq
    sta $0315
    lda #250
    sta $d012
    lda $d011
    and #$7f
    sta $d011
    lda #1
    sta $d019
    sta $d01a
    cli

    ldx #0                  ; pass 0: screen on
    jsr measure
    lda $d011
    and #%11101111          ; DEN=0
    sta $d011
    jsr wait_token          ; one whole frame with DEN=0 before measuring
    jsr wait_token
    ldx #1                  ; pass 1: screen off
    jsr measure
    lda $d011
    ora #%00010000
    sta $d011

    sei                     ; give the machine back
    lda #0
    sta $d01a
    lda #1
    sta $d019
    lda #$31
    sta $0314
    lda #$ea
    sta $0315
    lda #$81
    sta $dc0d               ; CIA 1 timer interrupt on again
    cli
    rts

; X = slot.  Counts loop passes over FRAMES frames into count_lo/hi,X
measure:
    jsr wait_token          ; start exactly at a token
    lda #0
    sta count_lo,x
    sta count_hi,x
    lda #FRAMES
    sta frames_left
count:
    inc count_lo,x          ; 7
    bne +                   ; 3 (2 + INC hi 7 = 9 on a wrap)
    inc count_hi,x
+   lda token               ; 4
    beq count               ; 3   -> 17 cycles per pass, 23 on a wrap
    lda #0
    sta token
    dec frames_left
    bne count
    rts

wait_token:
    lda #0
    sta token
-   lda token
    beq -
    rts

irq:
    lda #1
    sta $d019
    sta token
    jmp $ea81

token:       !byte 0
frames_left: !byte 0
count_lo:    !byte 0, 0
count_hi:    !byte 0, 0
done:        !byte 0
