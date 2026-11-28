!cpu 6510
!to "build/lab03.prg", cbm
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

SCORE   = $c100             ; scratch byte for the store examples
TABLE   = $c000             ; 16 bytes of known data
ROW     = $04f0             ; data straddling the $04ff/$0500 page boundary
PTR     = $fb               ; zero-page pointer pair $fb/$fc
PTR2    = $fd               ; second pair $fd/$fe

start:
    sei                     ; no KERNAL interrupt during the measurement
    lda $d011
    sta saved_d011
    and #%11101111          ; DEN=0: screen blanked, no badlines
    sta $d011
    ldx #2                  ; let two complete frames pass with DEN=0
frame:
-   bit $d011
    bpl -                   ; wait for raster line 256+
-   bit $d011
    bmi -                   ; wait for raster line 0
    dex
    bne frame
    jsr lab
    lda saved_d011
    sta $d011
    cli
    rts

lab:
; ---- known data -------------------------------------------------
    ldx #15
-   txa
    sta TABLE,x
    ora #$a0
    sta ROW,x
    eor #$f0
    sta ROW+16,x
    dex
    bpl -
    lda #<ROW
    sta PTR
    lda #>ROW
    sta PTR+1
    lda #<TABLE
    sta PTR2
    lda #>TABLE
    sta PTR2+1
    lda #$5a
    sta $02                 ; $02 is free; read back by the zero-page wrap
; ---- 3.2 through the accumulator ---------------------------------
ex_acc:
    lda #$05
    clc
    adc #$03
    sta SCORE
; ---- 3.6 zero and negative --------------------------------------
ex_nz:
    lda #$00
    lda #$7f
    lda #$80
    lda #$ff
    sta SCORE
; ---- 3.7 carry and overflow -------------------------------------
ex_cv:
    clc
    lda #$fe
    adc #$05
    clc
    lda #$7f
    adc #$01
    sec
    lda #$05
    sbc #$02
    sec
    lda #$02
    sbc #$05
; ---- 3.8 compare ------------------------------------------------
ex_cmp:
    lda #$27
    cmp #$28
    lda #$28
    cmp #$28
    lda #$29
    cmp #$28
; ---- 3.10 / 3.11 / 3.12 / 3.13 addressing modes ------------------
ex_modes:
    lda #$2a
    lda PTR
    lda TABLE
    sta PTR2                ; zero page store (PTR2 is rebuilt below)
    sta SCORE
    lda #<TABLE
    sta PTR2
    ldx #$04
    lda TABLE,x
    lda $fe,x               ; zero page,X: $fe+4 wraps to $02
    ldy #$0f
    lda ROW,y               ; $04ff, same page
    ldy #$10
    lda ROW,y               ; $0500, page crossed
    sta ROW,y               ; stores never pay the extra cycle
    ldy #$0f
    lda (PTR),y             ; ($fb)=$04f0 +$0f = $04ff
    ldy #$10
    lda (PTR),y             ; +$10 = $0500, page crossed
    ldx #$02
    lda (PTR,x)             ; X selects the pair at $fd: TABLE
; ---- 3.14 / 3.15 branches -----------------------------------------
ex_branch:
    lda #$01
    beq +                   ; not taken
+   lda #$00
    beq +                   ; taken, same page
+   jmp br_cross
    !align 255, 252, $ea    ; put the next branch at $xxfc
br_cross:
    beq br_target           ; taken, next PC $xxfe, target on the next page
    !fill 6, $ea
br_target:
    nop
lab_end:
    rts

saved_d011: !byte 0
