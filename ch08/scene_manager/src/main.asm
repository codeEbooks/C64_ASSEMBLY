!cpu 6510
!to "build/scene_manager.prg", cbm

* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

SCREEN_ROW  = $05e0         ; row 12
COLOR_ROW   = $d9e0
JOY2        = $dc00
CHROUT      = $ffd2
KERNAL_STOP = $ffe1
handler_ptr = $fb
table_ptr   = $fd
text_ptr    = $fd           ; shares table_ptr: free once the handler runs

STATE_TITLE = 0
STATE_PLAY  = 1
STATE_PAUSE = 2
STATE_QUIT  = 3
STATE_COUNT = 4
NO_STATE    = $ff

start:
    lda #$93
    jsr CHROUT
    lda #STATE_TITLE
    sta current_state
    lda #NO_STATE
    sta pending_state
    lda #0
    sta fire_latch
    sta player_x
    sta frame_no
    jsr scene_call_enter
frame:
    jsr wait_frame
    inc frame_no
    jsr scene_commit        ; transitions happen only here
    lda current_state
    cmp #STATE_QUIT
    beq leave
    jsr scene_call_update
    jsr scene_call_draw
!ifdef TEST {
    lda frame_no
    cmp #SCRIPT_END
    bne frame
} else {
    jsr KERNAL_STOP
    bne frame
}
    lda #STATE_QUIT
    jsr scene_request
    jmp frame
leave:
    rts

; in: A = requested state.  out: C=1 accepted (pending), C=0 rejected
scene_request:
    cmp #STATE_COUNT
    bcs reject
    cmp current_state
    beq reject
    sta pending_state
    sec
    rts
reject:
    clc
    rts

scene_commit:
    lda pending_state
    cmp #NO_STATE
    beq commit_done
    sta next_state
    jsr scene_call_exit     ; old state's exit
    lda next_state
    sta current_state
    lda #NO_STATE
    sta pending_state
    jsr scene_call_enter    ; new state's enter
commit_done:
    rts

scene_call_enter:
    lda #<enter_table
    ldx #>enter_table
    jmp call_state_table
scene_call_update:
    lda #<update_table
    ldx #>update_table
    jmp call_state_table
scene_call_draw:
    lda #<draw_table
    ldx #>draw_table
    jmp call_state_table
scene_call_exit:
    lda #<exit_table
    ldx #>exit_table
    ; falls into call_state_table

; in: A/X = table of four handler addresses
call_state_table:
    sta table_ptr
    stx table_ptr+1
    lda current_state
    asl
    tay
    lda (table_ptr),y
    sta handler_ptr
    iny
    lda (table_ptr),y
    sta handler_ptr+1
    jmp (handler_ptr)       ; tail call: the handler's RTS returns to our caller

title_enter:
    lda #0
    sta player_x
    rts
title_update:
    jsr fire_edge
    bcc +
    lda #STATE_PLAY
    jmp scene_request
+   rts
play_update:
    jsr fire_edge
    bcs pause_now
    inc player_x
    lda player_x
    cmp #40
    bcc +
    lda #0
    sta player_x
+   rts
pause_now:
    lda #STATE_PAUSE
    jmp scene_request
pause_update:
    jsr fire_edge
    bcc +
    lda #STATE_PLAY
    jmp scene_request
+   rts
quit_update:
noop:
    rts

title_draw:
    lda #<title_text
    ldx #>title_text
    ldy #1                  ; white (the first edition used 6: blue on blue)
    jmp draw_message
play_draw:
    lda #<play_text
    ldx #>play_text
    ldy #5
    jsr draw_message
    jsr clear_player_row
    ldx player_x
    lda #0                  ; @
    sta SCREEN_ROW+40,x
    lda #1
    sta COLOR_ROW+40,x
    rts
pause_draw:
    lda #<pause_text
    ldx #>pause_text
    ldy #7
    jmp draw_message
quit_enter:
    lda #$93
    jsr CHROUT
    lda #14
    sta $d020
    lda #6
    sta $d021
    rts

; in: A/X = text address, Y = color
draw_message:
    sta text_ptr
    stx text_ptr+1
    sty draw_color
    ldy #39
-   lda #$20
    sta SCREEN_ROW,y
    lda draw_color
    sta COLOR_ROW,y
    dey
    bpl -
    ldy #0
-   lda (text_ptr),y
    beq +
    sta SCREEN_ROW,y
    iny
    bne -
+   rts

; out: C=1 only on the frame the fire button goes down
fire_edge:
!ifdef TEST {
    ldx frame_no
    lda script,x            ; scripted input, one byte per frame
} else {
    lda JOY2
}
    and #$10                ; bit 4 = 0 while fire is pressed
    beq down
    lda #0
    sta fire_latch
    clc
    rts
down:
    lda fire_latch
    bne held
    inc fire_latch
    sec
    rts
held:
    clc
    rts

clear_player_row:
    ldy #39
-   lda #$20
    sta SCREEN_ROW+40,y
    lda #1
    sta COLOR_ROW+40,y
    dey
    bpl -
    rts

; wait for the start of the next frame: raster line 0, all nine bits
wait_frame:
-   lda $d012               ; still on line 0 from the last call?
    bne +
    bit $d011
    bpl -                   ; low byte 0 and bit 8 clear: line 0
+
-   lda $d012               ; low byte first ...
    bne -
    bit $d011               ; ... then bit 8: 0 means line 0, 1 means 256
    bmi -
    rts

enter_table:  !word title_enter, noop, noop, quit_enter
update_table: !word title_update, play_update, pause_update, quit_update
draw_table:   !word title_draw, play_draw, pause_draw, noop
exit_table:   !word noop, noop, noop, noop

title_text: !scr "title", 0
play_text:  !scr "play", 0
pause_text: !scr "pause", 0

current_state: !byte 0
pending_state: !byte NO_STATE
next_state:    !byte 0
fire_latch:    !byte 0
player_x:      !byte 0
draw_color:    !byte 0
frame_no:      !byte 0
!ifdef TEST {
SCRIPT_END = 200
FIRE = $ef                  ; joystick byte with bit 4 low
IDLE = $ff
script:                     ; frame:  0-29 title, 30 fire -> play,
    !fill 30, IDLE          ;         90 fire -> pause, 140 fire -> play
    !byte FIRE, FIRE, FIRE  ;         (a press lasts three frames)
    !fill 57, IDLE
    !byte FIRE, FIRE, FIRE
    !fill 47, IDLE
    !byte FIRE, FIRE, FIRE
    !fill 60, IDLE
}
