!cpu 6510
!to "build/leak.prg", cbm
!source "src/constants.asm"     ; the line the first edition forgot

* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

; call tree: start -> init_screen, draw_label, tick_player
;            tick_player -> update_player, render_player, render_status
;            render_status -> draw_hex_byte
start:
    cld
    tsx
    stx entry_sp            ; S as BASIC's SYS left it
    lda #10
    sta player_x
    lda #40
    sta delta_x       ; reaches MAX_X: the leaking path
    jsr init_screen
    jsr draw_label
    jsr tick_player
    tsx
    cpx entry_sp            ; balanced?
    bne stack_fault
    rts

stack_fault:
    lda #2
    sta $d020               ; red border: stop and inspect
    jmp stack_fault

tick_player:
    jsr update_player
    jsr render_player
    jsr render_status
    rts

; in: player_x, delta_x (0..255).  out: player_x, saturated at MAX_X
; mod: A, N, Z, C.  stack: 0 bytes beyond the return record
update_player:
    lda player_x
    clc
    adc delta_x
    cmp #MAX_X+1
    bcc store_player_x
    lda #MAX_X
store_player_x:
    sta player_x
    rts

render_player:
    ldx player_x
    lda #$00                ; screen code of @
    sta SCREEN+80,x         ; row 2
    lda #YELLOW
    sta COLOR_RAM+80,x
    rts

draw_label:
    ldx #0
label_loop:
    lda label_text,x
    beq label_done
    sta SCREEN,x
    lda #WHITE
    sta COLOR_RAM,x
    inx
    bne label_loop
label_done:
    rts

render_status:
    pha                     ; save A ...
    lda player_x
    cmp #MAX_X
    beq status_done         ; BUG: this exit forgets the PLA
    ldx #9
    jsr draw_hex_byte
    pla
status_done:
    rts

; in: A=byte, X=column.  out: X+2.  mod: A, Y, N, Z.  stack: +1
draw_hex_byte:
    pha
    lsr
    lsr
    lsr
    lsr
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    pla
    and #$0f
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    rts

init_screen:
    ldx #119                ; clear rows 0-2
clear_loop:
    lda #$20
    sta SCREEN,x
    lda #WHITE
    sta COLOR_RAM,x
    dex
    bpl clear_loop
    rts

label_text: !scr "player x:", 0
hex_chars:  !scr "0123456789abcdef"
player_x:   !byte 0
delta_x:    !byte 0
entry_sp:   !byte 0
