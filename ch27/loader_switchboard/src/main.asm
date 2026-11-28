!cpu 6510
!to "build/loader_switchboard.prg", cbm
; LOADER SWITCHBOARD
; Transport-neutral loader boundary for Chapter 27.
* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00
* = $0810
SCREEN          = $0400
COLOR_RAM       = $d800
!ifdef TEST {
JOY2            = test_joy
} else {
JOY2            = $dc00
}
VIC_BORDER      = $d020
VIC_BG          = $d021
RASTER          = $d012
STOP_SCAN       = $ffe1
SETLFS          = $ffba
SETNAM          = $ffbd
LOAD            = $ffd5
READST          = $ffb7
MSGFLG          = $9d
LIVE_WINDOW     = $c000
STAGE_WINDOW    = $c100
PAYLOAD_SIZE    = 256
HEADER_SIZE     = 8
MAGIC0          = $53
MAGIC1          = $43
MAGIC2          = $4e
MAGIC3          = $31
VERSION         = 1
DEVICE          = 8
BACKEND_KERNAL  = 0
BACKEND_FAST    = 1
ERR_UNAVAILABLE = $e0
LEFT            = 4
RIGHT           = 8
UP              = 1
DOWN            = 2
FIRE            = 16
FRAME_LINE      = 250
entry:
    jsr save_host
    lda #0
    sta selected_asset
    sta error_code
    sta joy_previous
    sta fallback_count
    sta success_count
    sta failure_count
    lda #$ff
    sta active_asset
    lda #BACKEND_FAST
    sta requested_backend
    sta fast_enabled
    jsr request_asset
main_loop:
    jsr wait_frame
!ifdef TEST {
    jsr test_feed
}
    jsr read_controls
    jsr STOP_SCAN
    bne main_loop
    jsr restore_host
    rts
save_host:
    lda VIC_BORDER
    sta old_border
    lda VIC_BG
    sta old_background
    lda MSGFLG
    sta old_msgflg
    lda #0
    sta MSGFLG
    jsr draw_labels
    rts
; The transaction owns staging.  A backend may never publish.
request_asset:
    lda #0
    sta error_code
    jsr poison_stage
    jsr fetch_selected
    bcs @rollback
    jsr validate_stage
    bcs @rollback
    jsr commit_stage
    lda selected_asset
    sta active_asset
    inc success_count
    lda #5
    sta VIC_BORDER
    lda LIVE_WINDOW+HEADER_SIZE
    and #$0f
    sta VIC_BG
    jmp show_status
@rollback:
    sta error_code
    inc failure_count
    lda #2
    sta VIC_BORDER
    jmp show_status
poison_stage:
    lda #$bd
    ldx #0
@byte:
    sta STAGE_WINDOW,x
    inx
    bne @byte
    rts
; Common ABI:
; in:  A = asset index
; out: C clear, X/Y = first address after payload
;      C set, A = stable error code
fetch_selected:
    lda requested_backend
    sta actual_backend
    beq @kernal
    jsr probe_fast
    bcc @fast
    inc fallback_count
    lda #BACKEND_KERNAL
    sta actual_backend
@kernal:
    lda selected_asset
    jmp fetch_kernal
@fast:
    lda selected_asset
    jmp (fast_vector)
probe_fast:
    lda fast_enabled
    beq @missing
    lda fast_signature+0
    cmp #$46
    bne @missing
    lda fast_signature+1
    cmp #$32
    bne @missing
    lda fast_signature+2
    cmp #$37
    bne @missing
    clc
    rts
@missing:
    lda #ERR_UNAVAILABLE
    sec
    rts
; Real KERNAL backend.  It obeys the same return contract.
fetch_kernal:
    tax
    lda filename_lo,x
    sta filename_ptr
    lda filename_hi,x
    sta filename_ptr+1
    lda filename_len,x
    sta filename_length
    lda #1
    ldx #DEVICE
    ldy #0
    jsr SETLFS
    lda filename_length
    ldx filename_ptr
    ldy filename_ptr+1
    jsr SETNAM
    lda #0
    ldx #<STAGE_WINDOW
    ldy #>STAGE_WINDOW
    jsr LOAD
    bcs @error
    stx kernal_end_lo
    sty kernal_end_hi
    jsr READST
    and #%10111111          ; bit 6 = end of file, normal after LOAD
    bne @error
    ldx kernal_end_lo
    ldy kernal_end_hi
    lda #0
    clc
    rts
@error:
    sec
    rts
; Deterministic test driver, not a serial fastloader.
; Replace this vector target with a real installed driver.
fetch_reference:
    beq @asset_a
    lda #<reference_b
    sta @read+1
    lda #>reference_b
    jmp @source_ready
@asset_a:
    lda #<reference_a
    sta @read+1
    lda #>reference_a
@source_ready:
    sta @read+2
    ldy #0
@copy:
@read:
    lda $ffff,y
    sta STAGE_WINDOW,y
    iny
    bne @copy
    ldx #<STAGE_WINDOW
    ldy #>(STAGE_WINDOW+PAYLOAD_SIZE)
    lda #0
    clc
    rts
validate_stage:
    cpx #<STAGE_WINDOW
    bne @bad_length
    cpy #>(STAGE_WINDOW+PAYLOAD_SIZE)
    bne @bad_length
    lda STAGE_WINDOW+0
    cmp #MAGIC0
    bne @bad_magic
    lda STAGE_WINDOW+1
    cmp #MAGIC1
    bne @bad_magic
    lda STAGE_WINDOW+2
    cmp #MAGIC2
    bne @bad_magic
    lda STAGE_WINDOW+3
    cmp #MAGIC3
    bne @bad_magic
    lda STAGE_WINDOW+4
    cmp #VERSION
    bne @bad_version
    lda selected_asset
    clc
    adc #1
    cmp STAGE_WINDOW+5
    bne @bad_id
    jsr checksum_stage
    cmp STAGE_WINDOW+6
    bne @bad_checksum
    clc
    rts
@bad_length:
    lda #$f0
    bne @reject
@bad_magic:
    lda #$f1
    bne @reject
@bad_version:
    lda #$f2
    bne @reject
@bad_id:
    lda #$f3
    bne @reject
@bad_checksum:
    lda #$f4
@reject:
    sec
    rts
checksum_stage:
    lda #0
    ldx #HEADER_SIZE
@xor:
    eor STAGE_WINDOW,x
    inx
    bne @xor
    rts
commit_stage:
    ldx #0
@copy:
    lda STAGE_WINDOW,x
    sta LIVE_WINDOW,x
    inx
    bne @copy
    rts
read_controls:
    lda JOY2
    eor #$ff
    and #$1f
    sta joy_now
    lda joy_previous
    eor #$ff
    and joy_now
    sta joy_edges
    lda joy_now
    sta joy_previous
    lda joy_edges
    and #LEFT
    beq @right
    lda #0
    sta selected_asset
    jsr request_asset
@right:
    lda joy_edges
    and #RIGHT
    beq @up
    lda #1
    sta selected_asset
    jsr request_asset
@up:
    lda joy_edges
    and #UP
    beq @down
    lda #BACKEND_KERNAL
    sta requested_backend
    jsr request_asset
@down:
    lda joy_edges
    and #DOWN
    beq @fire
    lda #BACKEND_FAST
    sta requested_backend
    jsr request_asset
@fire:
    lda joy_edges
    and #FIRE
    beq @done
    lda fast_enabled
    eor #1
    sta fast_enabled
    jsr request_asset
@done:
    rts
draw_labels:                ; clear the screen, print the fixed text
    ldx #0
@clear:
    lda #$20
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$300,x
    lda #0                  ; black text: the background shows the asset (white or red)
    sta COLOR_RAM,x
    sta COLOR_RAM+$100,x
    sta COLOR_RAM+$200,x
    sta COLOR_RAM+$300,x
    inx
    bne @clear
    ldx #39
@text:
    lda title_text,x
    sta SCREEN,x
    lda help_text,x
    sta SCREEN+40,x
    lda status_text,x
    sta SCREEN+160,x
    lda status_text+40,x
    sta SCREEN+200,x
    dex
    bpl @text
    rts

show_status:                ; asset, backends, error and counters as hex
    lda selected_asset
    clc
    adc #1
    sta SCREEN+160+6
    lda requested_backend
    jsr backend_letter
    sta SCREEN+160+14
    lda actual_backend
    jsr backend_letter
    sta SCREEN+160+20
    lda fast_enabled
    ora #$30
    sta SCREEN+160+27
    ldx #200+4
    lda error_code
    jsr hex_out
    ldx #200+11
    lda success_count
    jsr hex_out
    ldx #200+20
    lda failure_count
    jsr hex_out
    ldx #200+33
    lda fallback_count
    jsr hex_out
    rts
backend_letter:             ; 0 = k(ernal), 1 = f(ast)
    beq +
    lda #6
    rts
+   lda #11
    rts
hex_out:                    ; A as two hex digits at SCREEN+X (X < 256)
    pha
    lsr
    lsr
    lsr
    lsr
    jsr nibble
    sta SCREEN,x
    pla
    and #$0f
    jsr nibble
    sta SCREEN+1,x
    rts
nibble:
    cmp #10
    bcc +
    sbc #9
    rts
+   adc #$30
    rts
title_text:  !scr "loader switchboard: one abi, two drivers"
help_text:   !scr "l/r asset  up kernal  down fast fire off"
status_text: !scr "asset:-  want:- got:- fast:-            "
             !scr "err:--  ok:--  fail:--  fallback:--     "

wait_frame:
    lda #FRAME_LINE
@enter:
    cmp RASTER
    bne @enter
@leave:
    cmp RASTER
    beq @leave
    rts
restore_host:
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_msgflg
    sta MSGFLG
    rts
name_a: !pet "switcha"     ; lower case in !pet: the usual capitals on disk
name_a_end:
name_b: !pet "switchb"
name_b_end:
filename_lo:  !byte <name_a,<name_b
filename_hi:  !byte >name_a,>name_b
filename_len: !byte name_a_end-name_a,name_b_end-name_b
!ifdef TEST {
; ---- test only: a run-length script of joystick bytes, one byte per frame ----
test_feed:
    lda run_left
    bne @same
    ldx script_pos
    cpx #script_end-script
    bcs @idle
    lda script,x
    sta run_left
    lda script+1,x
    sta run_value
    inx
    inx
    stx script_pos
@same:
    dec run_left
    lda run_value
    sta test_joy
    rts
@idle:
    lda #$ff
    sta test_joy
    rts
run_left:   !byte 0
run_value:  !byte $ff
script_pos: !byte 0
script:
    !byte 30, $ff
    !byte 1, $f7
    !byte 50, $ff
    !byte 1, $fe
    !byte 50, $ff
    !byte 1, $fb
    !byte 50, $ff
    !byte 1, $f7
    !byte 50, $ff
    !byte 1, $fd
    !byte 50, $ff
    !byte 1, $ef
    !byte 50, $ff
    !byte 1, $fb
    !byte 50, $ff
    !byte 30, $ff
script_end:
}
test_joy:   !byte $ff
fast_signature: !byte $46,$32,$37
!align 1, 0                 ; JMP (vector) must not start at $xxFF: the 6510 would take
fast_vector:    !word fetch_reference   ; the high byte from $xx00 of the same page
fast_enabled:   !byte 0
requested_backend: !byte 0
actual_backend: !byte 0
selected_asset: !byte 0
active_asset:   !byte 0
fallback_count: !byte 0
success_count:  !byte 0
failure_count:  !byte 0
error_code:     !byte 0
kernal_end_lo:  !byte 0
kernal_end_hi:  !byte 0
filename_ptr:   !word 0
filename_length: !byte 0
joy_now:        !byte 0
joy_previous:   !byte 0
joy_edges:      !byte 0
old_border:     !byte 0
old_background: !byte 0
old_msgflg:     !byte 0
reference_a:
    !text "SCN1"
    !byte VERSION,1,$a1,0,$a1
    !fill 247,0
reference_b:
    !text "SCN1"
    !byte VERSION,2,$b2,0,$b2
    !fill 247,0
