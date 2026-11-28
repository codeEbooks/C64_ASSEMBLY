!cpu 6510
!to "build/scene_ferry.prg", cbm
; SCENE FERRY
; Transactional KERNAL multi-load laboratory for Chapter 25.
* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00
* = $0810
SCREEN       = $0400
COLOR_RAM    = $d800
!ifdef TEST {
JOY2         = test_joy
} else {
JOY2         = $dc00
}
VIC_BORDER   = $d020
VIC_BG       = $d021
RASTER       = $d012
STOP_SCAN    = $ffe1
SETLFS       = $ffba
SETNAM       = $ffbd
LOAD         = $ffd5
READST       = $ffb7
MSGFLG       = $9d
LIVE_WINDOW  = $c000
STAGE_WINDOW = $c100
PAYLOAD_SIZE = 256
HEADER_SIZE  = 8
WINDOW_WIDTH = 31
MAGIC0       = $53
MAGIC1       = $43
MAGIC2       = $4e
MAGIC3       = $31
VERSION      = 1
DEVICE       = 8
LEFT         = 4
RIGHT        = 8
FIRE         = 16
FRAME_LINE   = 250
entry:
    jsr save_host
    jsr install_display
    lda #$ff
    sta active_scene
    lda #0
    sta requested_scene
    sta error_code
    sta joy_previous
    jsr request_load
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
    rts
install_display:
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    ldx #0
@clear:
    lda #$20
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$300,x
    lda #1
    sta COLOR_RAM,x
    sta COLOR_RAM+$100,x
    sta COLOR_RAM+$200,x
    sta COLOR_RAM+$300,x
    inx
    bne @clear
    ldx #39
@labels:
    lda title_text,x
    sta SCREEN,x
    lda control_text,x
    sta SCREEN+40,x
    lda map_text,x
    sta SCREEN+120,x
    dex
    bpl @labels
    rts
request_load:
    lda requested_scene
    beq @scene_a
    cmp #1
    beq @scene_b
    lda #<name_missing
    sta filename_ptr
    lda #>name_missing
    sta filename_ptr+1
    lda #name_missing_end-name_missing
    sta filename_length
    lda #3
    sta expected_id
    jmp @open_transaction
@scene_a:
    lda #<name_scene_a
    sta filename_ptr
    lda #>name_scene_a
    sta filename_ptr+1
    lda #name_scene_a_end-name_scene_a
    sta filename_length
    lda #1
    sta expected_id
    jmp @open_transaction
@scene_b:
    lda #<name_scene_b
    sta filename_ptr
    lda #>name_scene_b
    sta filename_ptr+1
    lda #name_scene_b_end-name_scene_b
    sta filename_length
    lda #2
    sta expected_id
@open_transaction:
    lda #0
    sta error_code
    jsr poison_stage
    jsr load_to_stage
    bcs @rollback
    jsr validate_stage
    bcs @rollback
    jsr commit_stage
    lda requested_scene
    sta active_scene
    inc success_count
    jmp @publish
@rollback:
    inc failure_count
@publish:
    lda success_count
    beq @status_only
    jsr render_live
@status_only:
    jsr update_status
    rts
poison_stage:
    lda #$bd
    ldx #0
@byte:
    sta STAGE_WINDOW,x
    inx
    bne @byte
    rts
load_to_stage:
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
    bcs @kernal_error
    cpx #<STAGE_WINDOW
    bne @bad_length
    cpy #>(STAGE_WINDOW+PAYLOAD_SIZE)
    bne @bad_length
    jsr READST
    and #%10111111          ; bit 6 is end of file: normal at the end of a LOAD
    beq @ok
    sta error_code
    sec
    rts
@bad_length:
    lda #$fe
    sta error_code
    sec
    rts
@kernal_error:
    sta error_code
    sec
    rts
@ok:
    clc
    rts
validate_stage:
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
    lda STAGE_WINDOW+5
    cmp expected_id
    bne @bad_id
    jsr checksum_stage
    lda checksum
    cmp STAGE_WINDOW+6
    bne @bad_checksum
    clc
    rts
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
    sta error_code
    sec
    rts
checksum_stage:
    lda #0
    ldx #HEADER_SIZE
@xor:
    eor STAGE_WINDOW,x
    inx
    bne @xor
    sta checksum
    rts
commit_stage:
    ldx #0
@copy:
    lda STAGE_WINDOW,x
    sta LIVE_WINDOW,x
    inx
    bne @copy
    rts
render_live:
    ldx #0
@row:
    stx row_index
    lda live_row_lo,x
    sta @store+1
    lda live_row_hi,x
    sta @store+2
    txa
    asl
    asl
    asl
    asl
    asl
    sec
    sbc row_index
    clc
    adc #HEADER_SIZE
    tay
    lda #WINDOW_WIDTH
    sta column_count
@column:
    lda LIVE_WINDOW,y
@store:
    sta $ffff
    inc @store+1
    bne @next
    inc @store+2
@next:
    iny
    dec column_count
    bne @column
    inx
    cpx #8
    bne @row
    rts
update_status:
    ldx #39
@template:
    lda status_text,x
    sta SCREEN+920,x
    dex
    bpl @template
    lda active_scene
    cmp #$ff
    bne @active_id
    lda #$2d
    bne @active_ready
@active_id:
    clc
    adc #1
@active_ready:
    sta SCREEN+925
    lda error_code
    ldx #13
    jsr byte_to_status
    lda success_count
    ldx #20
    jsr byte_to_status
    lda failure_count
    ldx #29
    jsr byte_to_status
    rts
byte_to_status:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr nibble_to_screen
    sta SCREEN+920,x
    inx
    pla
    and #$0f
    jsr nibble_to_screen
    sta SCREEN+920,x
    rts
nibble_to_screen:
    cmp #10
    bcc @digit
    sec
    sbc #9
    rts
@digit:
    clc
    adc #$30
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
    sta requested_scene
    jsr request_load
@right:
    lda joy_edges
    and #RIGHT
    beq @fire
    lda #1
    sta requested_scene
    jsr request_load
@fire:
    lda joy_edges
    and #FIRE
    beq @done
    lda #2
    sta requested_scene
    jsr request_load
@done:
    rts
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
title_text:
    !scr "scene ferry / transactional multi-load  "
control_text:
    !scr "left:a right:b fire:missing  stop:exit  "
map_text:
    !scr "stage $c100 -> validate -> live $c000   "
status_text:
    !scr "live:a error:00  ok:00  fail:00         "
name_scene_a: !pet "scenea"   ; lower case in !pet = the normal capitals on disk
name_scene_a_end:
name_scene_b: !pet "sceneb"
name_scene_b_end:
name_missing: !pet "missing"
name_missing_end:
live_row_lo:
    !for row,5,12 {!byte <(SCREEN+row*40+4)}
live_row_hi:
    !for row,5,12 {!byte >(SCREEN+row*40+4)}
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
    !byte 40, $ff
    !byte 1, $f7
    !byte 40, $ff
    !byte 1, $ef
    !byte 40, $ff
    !byte 1, $fb
    !byte 40, $ff
    !byte 1, $f7
    !byte 40, $ff
    !byte 40, $ff
script_end:
}
test_joy:   !byte $ff
filename_ptr:    !word 0
filename_length: !byte 0
expected_id:     !byte 0
active_scene:    !byte 0
requested_scene: !byte 0
error_code:      !byte 0
checksum:        !byte 0
success_count:   !byte 0
failure_count:   !byte 0
column_count:    !byte 0
row_index:       !byte 0
joy_now:         !byte 0
joy_previous:    !byte 0
joy_edges:       !byte 0
old_border:      !byte 0
old_background:  !byte 0
old_msgflg:      !byte 0
; LIVE_WINDOW and STAGE_WINDOW are reserved by the memory map above, not stored in the PRG:
; filling them here would pad the file from $0801 all the way to $C1FF.
