!cpu 6510
!to "build/lab04.prg", cbm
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
    sei
    lda $d011
    sta saved_d011
    and #%11101111          ; DEN=0: screen blanked, no badlines
    sta $d011
    ldx #2                  ; two complete frames with DEN=0
frame:
-   bit $d011
    bpl -
-   bit $d011
    bmi -
    dex
    bne frame
    jsr lab
    lda saved_d011
    sta $d011
    cli
    rts
saved_d011: !byte 0

lab:
    cld
; ---- 4.2 one-byte addition ----------------------------------------
ex_add8:
    clc
    lda #$c8                ; 200
    adc #$64                ; +100 = 300: A=$2C, C=1
; ---- 4.3 sixteen-bit addition: pos = $12E8 + $0125 -----------------
ex_add16:
    clc
    lda pos_lo
    adc delta_lo
    sta pos_lo
    lda pos_hi
    adc delta_hi
    sta pos_hi
; ---- 4.4 saturating decrement, tried with energy = 3 and energy = 0
ex_sat:
    lda #3
    sta energy
    jsr lose_one
    lda #0
    sta energy
    jsr lose_one
    jmp ex_sub16
lose_one:
    sec
    lda energy
    sbc #1
    bcc already_empty       ; C=0: a borrow, the result would wrap
    sta energy
already_empty:
    rts
; ---- 4.4 sixteen-bit subtraction: timer = $0200 - $0001 ------------
ex_sub16:
    sec
    lda timer_lo
    sbc elapsed_lo
    sta timer_lo
    lda timer_hi
    sbc elapsed_hi
    sta timer_hi
; ---- 4.5 carry versus overflow -------------------------------------
ex_cv:
    clc
    lda #$7f
    adc #$01                ; signed +127+1: V=1, C=0
    clc
    lda #$ff
    adc #$01                ; unsigned 255+1: C=1, V=0
; ---- 4.6 sixteen-bit counter with INC -------------------------------
ex_inc16:
    inc frame_lo            ; $FF -> $00, Z=1
    bne frame_ready
    inc frame_hi            ; $00 -> $01
frame_ready:
; ---- 4.7 shifts ---------------------------------------------------
ex_shift:
    lda #$4b                ; %01001011
    asl                     ; A=$96, C=0
    lsr                     ; A=$4B, C=0
    lda #$81
    asl                     ; A=$02, C=1
; ---- 4.8 sixteen-bit shifts through carry -------------------------
ex_rot16:
    clc
    rol value_lo            ; $C3A5 << 1
    rol value_hi
    clc
    ror value_hi            ; and back >> 1
    ror value_lo
; ---- 4.9-4.11 masks ------------------------------------------------
ex_mask:
    lda player_bits         ; %00000101: ALIVE + POWER
    and #POWER
    lda player_bits
    ora #SHIELD             ; set bit 1
    eor #FLASH              ; toggle bit 7
    and #%11111101          ; clear bit 1
    sta player_bits
    lda #SHIELD
    bit player_bits         ; Z=1: shield off; N=bit 7, V=bit 6 of memory
; ---- 4.17 a sixteen-pass delay ------------------------------------
ex_delay:
    ldx #16
delay_loop:
    dex
    bne delay_loop
; ---- Exercise 4.1: the carry table ---------------------------------
ex_table:
    clc
    lda #$00
    adc #$00
    clc
    lda #$7f
    adc #$01
    clc
    lda #$80
    adc #$80
    clc
    lda #$ff
    adc #$01
    clc
    lda #$ff
    adc #$ff
lab_end:
    rts

ALIVE  = %00000001
SHIELD = %00000010
POWER  = %00000100
FLASH  = %10000000
pos_lo:      !byte $e8
pos_hi:      !byte $12
delta_lo:    !byte $25
delta_hi:    !byte $01
energy:      !byte 0
timer_lo:    !byte $00
timer_hi:    !byte $02
elapsed_lo:  !byte $01
elapsed_hi:  !byte $00
frame_lo:    !byte $ff
frame_hi:    !byte $00
value_lo:    !byte $a5
value_hi:    !byte $c3
player_bits: !byte %00000101
