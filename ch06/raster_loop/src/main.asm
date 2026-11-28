!cpu 6510
!to "build/raster_loop.prg", cbm
!source "src/constants.asm"     ; missing in the first edition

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
    cld
    lda #10
    sta player_x
    sta old_x
    lda #0
    sta frame_ready
    sta frame_tick
    sta frame_div
    jsr draw_player
    jsr install_irq

main_loop:
    jsr take_frame          ; C=1: a frame token was waiting
    bcc poll_stop
    inc frame_div
    lda frame_div
    and #$03                ; move once every four frames
    bne poll_stop
    jsr step_player
    jsr draw_player
poll_stop:
    jsr KERNAL_STOP         ; Z=1 when RUN/STOP is down
    bne main_loop
    jsr remove_irq
    rts

install_irq:
    sei                     ; nothing may interrupt a half-written vector
    lda IRQ_VECTOR
    sta old_irq
    lda IRQ_VECTOR+1
    sta old_irq+1
    lda #<raster_irq
    sta IRQ_VECTOR
    lda #>raster_irq
    sta IRQ_VECTOR+1
    lda #RASTER_LINE
    sta VIC_RASTER
    lda VIC_CTRL1
    and #$7f                ; compare bit 8 = 0, keep the display bits
    sta VIC_CTRL1
    lda #$01
    sta VIC_IRQ_STATUS      ; clear a stale raster latch
    lda VIC_IRQ_ENABLE
    ora #$01
    sta VIC_IRQ_ENABLE      ; then allow raster interrupts
    cli
    rts

remove_irq:
    sei
    lda VIC_IRQ_ENABLE
    and #$fe
    sta VIC_IRQ_ENABLE
    lda #$01
    sta VIC_IRQ_STATUS
    lda old_irq
    sta IRQ_VECTOR
    lda old_irq+1
    sta IRQ_VECTOR+1
    cli
    rts

; entered from the KERNAL with A, X, Y already saved
raster_irq:
    lda VIC_IRQ_STATUS
    and #$01
    beq chain_kernal        ; not ours: the CIA timer
raster_hit:
    lda #$01
    sta VIC_IRQ_STATUS      ; acknowledge
    inc BORDER              ; a visible bracket around the work
    inc frame_tick
    lda #$01
    sta frame_ready
    dec BORDER
    jmp KERNAL_IRQ_EXIT
chain_kernal:
    jmp KERNAL_IRQ

; out: C=1 if a frame token was taken
take_frame:
    sei                     ; read and clear as one transaction
    lda frame_ready
    beq no_frame
    lda #0
    sta frame_ready
    cli
    sec
    rts
no_frame:
    cli
    clc
    rts

step_player:
    inc player_x
    lda player_x
    cmp #40
    bcc step_done
    lda #0
    sta player_x
step_done:
    rts

draw_player:
    ldx old_x
    lda #$20                ; erase the old cell
    sta PLAYER_ROW,x
    ldx player_x
    lda #$00                ; screen code of @
    sta PLAYER_ROW,x
    lda #$07
    sta PLAYER_COLOR,x
    stx old_x
    rts

old_irq:     !word 0
frame_ready: !byte 0
frame_tick:  !byte 0
frame_div:   !byte 0
player_x:    !byte 0
old_x:       !byte 0
