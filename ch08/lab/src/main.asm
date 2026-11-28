!cpu 6510
!to "build/lab08.prg", cbm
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
; ---- 8.13 branch dispatch: one call for each state 0..3 -------------
ex_branch:
    ldx #0
-   stx state
    jsr dispatch_branch
    ldx state
    inx
    cpx #4
    bne -
; ---- 8.14 table dispatch through an RTS trampoline -----------------
ex_table:
    ldx #0
-   stx state
    jsr dispatch_table
    ldx state
    inx
    cpx #4
    bne -
lab_end:
    rts

dispatch_branch:
    lda state
    beq h_title
    cmp #1
    beq h_play
    cmp #2
    beq h_pause
    jmp h_quit

; push (handler-1) and let RTS jump there: the handler's own RTS
; then returns to whoever called dispatch_table
dispatch_table:
    lda state
    asl
    tax
    lda handlers+1,x
    pha
    lda handlers,x
    pha
    rts

h_title: rts
h_play:  rts
h_pause: rts
h_quit:  rts
lab_code_end:
    rts

handlers: !word h_title-1, h_play-1, h_pause-1, h_quit-1
state:    !byte 0
