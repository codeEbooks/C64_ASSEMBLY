!cpu 6510
!to "build/release_sentinel.prg", cbm
; RELEASE SENTINEL
; Boot diagnostics and cartridge reset-probe for Chapter 28.
* = $0801
    !byte $0b,$08,$0a,$00,$9e
    !text "2064"
    !byte $00,$00,$00
* = $0810
SCREEN       = $0400
COLOR_RAM    = $d800
VIC_BORDER   = $d020
VIC_BG       = $d021
RASTER       = $d012
PAL_NTSC     = $02a6
STOP_SCAN    = $ffe1
PLOT         = $fff0
CHROUT       = $ffd2
MSGFLG       = $9d
SCREEN_WIDTH = 40
REPORT_ROW   = 3
PASS_COLOR   = 5
FAIL_COLOR   = 2
entry:
    jsr save_host
    jsr clear_screen
    jsr run_suite
    jsr render_report
!ifdef TEST {
report_done:
    nop                     ; test only: a probe address that runs once
}
@wait:
    jsr STOP_SCAN
    bne @wait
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
clear_screen:
    lda #$93
    jsr CHROUT
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    rts
run_suite:
    lda #0
    sta failure_bits
    sta pass_count
    sta video_standard
    sta cartridge_seen
    sta raster_wraps
    jsr test_pal_ntsc
    jsr test_memory_window
    jsr test_raster_progress
    jsr test_cart_probe
    lda failure_bits
    beq @passed
    lda #FAIL_COLOR
    sta VIC_BORDER
    rts
@passed:
    lda #PASS_COLOR
    sta VIC_BORDER
    rts
test_pal_ntsc:
    lda PAL_NTSC
    cmp #2
    bcc @ok
    lda failure_bits
    ora #%00000001
    sta failure_bits
    rts
@ok:
    sta video_standard
    inc pass_count
    rts
test_memory_window:
    lda $c000
    sta saved_c000
    lda #$55
    sta $c000
    cmp $c000
    bne @fail
    lda #$aa
    sta $c000
    cmp $c000
    bne @fail
    lda saved_c000
    sta $c000
    inc pass_count
    rts
@fail:
    lda saved_c000
    sta $c000
    lda failure_bits
    ora #%00000010
    sta failure_bits
    rts
test_raster_progress:
    lda RASTER
    sta raster_previous
    ldx #0
@sample:
    lda RASTER
    cmp raster_previous
    beq @sample
    cmp raster_previous
    bcs @forward
    inc raster_wraps
@forward:
    sta raster_previous
    inx
    bne @sample
    lda raster_wraps
    beq @fail
    inc pass_count
    rts
@fail:
    lda failure_bits
    ora #%00000100
    sta failure_bits
    rts
test_cart_probe:
    lda $8004
    cmp #$c3
    bne @absent
    lda $8005
    cmp #$c2
    bne @absent
    lda $8006
    cmp #$cd
    bne @absent
    lda $8007
    cmp #$38
    bne @absent
    lda $8008
    cmp #$30
    bne @absent
    lda #1
    sta cartridge_seen
@absent:
    inc pass_count
    rts
render_report:
    ldx #0
@copy:
    lda report_text,x
    beq @status
    jsr CHROUT
    inx
    bne @copy
@status:
    ldx #REPORT_ROW
    ldy #14
    clc                     ; carry clear: PLOT moves the cursor (set: it reads it)
    jsr PLOT
    lda video_standard
    beq @ntsc
    lda #$50
    bne @video_ready
@ntsc:
    lda #$4e
@video_ready:
    jsr CHROUT
    ldx #REPORT_ROW+1
    ldy #14
    clc                     ; carry clear: PLOT moves the cursor (set: it reads it)
    jsr PLOT
    lda cartridge_seen
    beq @cart_no
    lda #$59
    bne @cart_ready
@cart_no:
    lda #$4e
@cart_ready:
    jsr CHROUT
    ldx #REPORT_ROW+2
    ldy #14
    clc                     ; carry clear: PLOT moves the cursor (set: it reads it)
    jsr PLOT
    lda failure_bits
    jsr print_hex
    ldx #REPORT_ROW+3
    ldy #14
    clc                     ; carry clear: PLOT moves the cursor (set: it reads it)
    jsr PLOT
    lda pass_count
    jsr print_hex
    rts
print_hex:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr nibble_to_ascii
    jsr CHROUT
    pla
    and #$0f
    jsr nibble_to_ascii
    jmp CHROUT
nibble_to_ascii:
    cmp #10
    bcc @digit
    clc
    adc #$37
    rts
@digit:
    clc
    adc #$30
    rts
restore_host:
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_msgflg
    sta MSGFLG
    rts
report_text:
    !pet "release sentinel",13
    !pet "boot qualification",13,13
    !pet "video       : -",13
    !pet "cartridge   : -",13
    !pet "failure bits: 00",13
    !pet "passes      : 00",13,13
    !pet "green border = pass",13
    !pet "red border   = fail",13
    !pet "run/stop exits",0
failure_bits:    !byte 0
pass_count:      !byte 0
video_standard:  !byte 0
cartridge_seen:  !byte 0
raster_previous: !byte 0
raster_wraps:    !byte 0
saved_c000:      !byte 0
old_border:      !byte 0
old_background:  !byte 0
old_msgflg:      !byte 0
