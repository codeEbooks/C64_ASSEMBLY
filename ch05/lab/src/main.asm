!cpu 6510
!to "build/lab05.prg", cbm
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
; ---- 5.2-5.4 push, pull and status ---------------------------------
ex_push:
    tsx                     ; X = S
    lda #$a5
    pha                     ; writes $01xx, then S-1
    lda #$00
    php                     ; pushes P (Z=1 here)
    lda #$7f
    plp                     ; P back: Z=1 again although A=$7F
    pla                     ; A=$A5, N=1 from the restored byte
    tsx                     ; back to the starting S
; ---- 5.5 JSR and RTS ----------------------------------------------
ex_call:
    jsr leaf
    nop
; ---- 5.9 value in A, success in C -----------------------------------
ex_carry:
    lda #5
    sta cost
    jsr try_spend_energy    ; energy 12 -> 7, C=1
    lda #9
    sta cost
    jsr try_spend_energy    ; 7 < 9: C=0, energy unchanged
; ---- 5.14 tail call ------------------------------------------------
ex_tail:
    jsr wrapper             ; wrapper JMPs to leaf; leaf's RTS comes back here
    nop
lab_end:
    rts

leaf:
    tsx                     ; S inside a callee: two bytes lower
    rts

wrapper:
    lda #1
    jmp leaf                ; tail call: no second return record

; out: C=1 and A=new energy, or C=0 and A=current energy
try_spend_energy:
    lda energy
    cmp cost
    bcc spend_failed
    sbc cost                ; CMP left C=1: no borrow
    sta energy
    sec
    rts
spend_failed:
    clc
    rts

lab_code_end:
    rts
energy: !byte 12
cost:   !byte 0
