; RLE Forge - bounded decompression and transactional publication
; Assemble with ACME: acme rle_forge.asm
!cpu 6510
!to "build/rle_forge.prg",cbm
SCREEN       = $0400
COLOR        = $d800
STAGE        = $c000
LIVE         = $c400
OUT_SIZE_LO  = $e8
OUT_SIZE_HI  = $03
ERR_HEADER   = $f1
ERR_TOKEN    = $f2
ERR_OUTPUT   = $f3
ERR_INPUT    = $f4
ERR_CHECKSUM = $f5
SRC_LO       = $fb
SRC_HI       = $fc
DST_LO       = $fd
DST_HI       = $fe
* = $0801
!byte $0c,$08,$0a,$00,$9e
!text "2064"
!byte 0,0,0
* = $0810
start:
    jsr save_host
    jsr install_display
    lda #$ff
    sta active_asset
    lda #0
    sta success_count
    sta failure_count
    sta joy_previous
    sta selected_asset
    jsr request_asset
!ifdef TEST {
!if TEST = 2 {
    ldx #0
-   stx adv_index
    txa
    clc
    adc #3
    sta selected_asset
    jsr request_asset
    ldx adv_index
    lda error_code
    sta adv_results,x
    inx
    cpx #8
    bne -
adv_done:
}
}
main_loop:
!ifdef TEST {
-   lda $d012               ; test only: one script step per frame
    cmp #250
    bne -
-   lda $d012
    cmp #250
    beq -
    jsr test_feed
}
    jsr $ffe1
    bne @continue
    jmp exit_program
@continue:
    jsr read_controls
    lda joy_edge
    and #$10
    bne request_bad
    lda joy_edge
    and #$04
    bne request_a
    lda joy_edge
    and #$08
    bne request_b
    jmp main_loop
request_a:
    lda #0
    beq request_from_a
request_b:
    lda #1
request_from_a:
    sta selected_asset
    jsr request_asset
    jmp main_loop
request_bad:
    lda #2
    sta selected_asset
    jsr request_asset
    jmp main_loop
request_asset:
    jsr decode_selected
    bcs @failure
    jsr commit_stage
    lda selected_asset
    sta active_asset
    inc success_count
    lda #0
    sta error_code
    jsr render_live
    jsr update_status
    rts
@failure:
    inc failure_count
    jsr update_status
    rts
decode_selected:
    lda #0
    sta error_code
    ldx selected_asset
    lda asset_address_lo,x
    sta SRC_LO
    lda asset_address_hi,x
    sta SRC_HI
    ldy #0
    lda (SRC_LO),y
    cmp #$52
    beq @magic0_ok
    jmp @bad_header
@magic0_ok:
    iny
    lda (SRC_LO),y
    cmp #$4c
    beq @magic1_ok
    jmp @bad_header
@magic1_ok:
    iny
    lda (SRC_LO),y
    cmp #$45
    beq @magic2_ok
    jmp @bad_header
@magic2_ok:
    iny
    lda (SRC_LO),y
    cmp #$31
    beq @magic3_ok
    jmp @bad_header
@magic3_ok:
    iny
    lda (SRC_LO),y
    cmp #1
    beq @version_ok
    jmp @bad_header
@version_ok:
    iny
    lda (SRC_LO),y
    sta packed_left_lo
    sta packed_total_lo
    iny
    lda (SRC_LO),y
    sta packed_left_hi
    sta packed_total_hi
    iny
    lda (SRC_LO),y
    cmp #OUT_SIZE_LO
    beq @out_low_ok
    jmp @bad_contract
@out_low_ok:
    iny
    lda (SRC_LO),y
    cmp #OUT_SIZE_HI
    beq @out_high_ok
    jmp @bad_contract
@out_high_ok:
    iny
    lda (SRC_LO),y
    sta expected_checksum
    iny
    lda (SRC_LO),y
    beq @reserved_ok
    jmp @bad_contract
@reserved_ok:
    clc
    lda SRC_LO
    adc #11
    sta SRC_LO
    bcc @source_ready
    inc SRC_HI
@source_ready:
    lda #<STAGE
    sta DST_LO
    lda #>STAGE
    sta DST_HI
    lda #OUT_SIZE_LO
    sta output_left_lo
    lda #OUT_SIZE_HI
    sta output_left_hi
    lda #0
    sta actual_checksum
@next_token:
    lda output_left_lo
    ora output_left_hi
    bne @need_token
    jmp @finish
@need_token:
    jsr read_packed
    bcc @control_ready
    jmp @return_failure
@control_ready:
    beq @literal_token
    sta token_left
    jsr read_packed
    bcc @run_value_ready
    jmp @return_failure
@run_value_ready:
    sta token_value
@run_loop:
    lda token_value
    jsr write_stage
    bcc @run_written
    jmp @return_failure
@run_written:
    dec token_left
    bne @run_loop
    jmp @next_token
@literal_token:
    jsr read_packed
    bcc @literal_length_ready
    jmp @return_failure
@literal_length_ready:
    bne @literal_count_ok
    jmp @bad_token
@literal_count_ok:
    sta token_left
@literal_loop:
    jsr read_packed
    bcc @literal_value_ready
    jmp @return_failure
@literal_value_ready:
    jsr write_stage
    bcc @literal_written
    jmp @return_failure
@literal_written:
    dec token_left
    bne @literal_loop
    jmp @next_token
@finish:
    lda packed_left_lo
    ora packed_left_hi
    beq @packed_finished
    jmp @bad_output
@packed_finished:
    lda actual_checksum
    cmp expected_checksum
    beq @checksum_ok
    jmp @bad_checksum
@checksum_ok:
    clc
    rts
@bad_header:
    lda #ERR_HEADER
    bne @publish_error
@bad_contract:              ; a header field the decoder cannot honour
    lda #ERR_HEADER
    bne @publish_error
@bad_token:
    lda #ERR_TOKEN
    bne @publish_error
@bad_output:
    lda #ERR_OUTPUT
    bne @publish_error
@bad_checksum:
    lda #ERR_CHECKSUM
@publish_error:
    sta error_code
@return_failure:
    sec
    rts
read_packed:
    lda packed_left_lo
    ora packed_left_hi
    bne @available
    lda #ERR_INPUT
    sta error_code
    sec
    rts
@available:
    ldy #0
    lda (SRC_LO),y
    pha
    inc SRC_LO
    bne @source_advanced
    inc SRC_HI
@source_advanced:
    lda packed_left_lo
    bne @dec_low
    dec packed_left_hi
@dec_low:
    dec packed_left_lo
    pla
    clc
    rts
write_stage:
    sta token_value
    lda output_left_lo
    ora output_left_hi
    bne @space
    lda #ERR_OUTPUT
    sta error_code
    sec
    rts
@space:
    lda token_value
    ldy #0
    sta (DST_LO),y
    eor actual_checksum
    sta actual_checksum
    inc DST_LO
    bne @dest_advanced
    inc DST_HI
@dest_advanced:
    lda output_left_lo
    bne @dec_low
    dec output_left_hi
@dec_low:
    dec output_left_lo
    clc
    rts
commit_stage:
    lda #<STAGE
    sta SRC_LO
    lda #>STAGE
    sta SRC_HI
    lda #<LIVE
    sta DST_LO
    lda #>LIVE
    sta DST_HI
    jsr copy_output
    rts
render_live:
    lda #<LIVE
    sta SRC_LO
    lda #>LIVE
    sta SRC_HI
    lda #<SCREEN
    sta DST_LO
    lda #>SCREEN
    sta DST_HI
    jsr copy_output
    rts
copy_output:
    lda #OUT_SIZE_LO
    sta copy_left_lo
    lda #OUT_SIZE_HI
    sta copy_left_hi
@loop:
    ldy #0
    lda (SRC_LO),y
    sta (DST_LO),y
    inc SRC_LO
    bne @source_ok
    inc SRC_HI
@source_ok:
    inc DST_LO
    bne @dest_ok
    inc DST_HI
@dest_ok:
    lda copy_left_lo
    bne @dec_low
    dec copy_left_hi
@dec_low:
    dec copy_left_lo
    lda copy_left_lo
    ora copy_left_hi
    bne @loop
    rts
read_controls:
!ifdef TEST {
    lda test_joy
} else {
    lda $dc00
}
    eor #$ff
    and #$1c
    sta joy_current
    eor joy_previous
    and joy_current
    sta joy_edge
    lda joy_current
    sta joy_previous
    rts
update_status:
    lda active_asset
    cmp #$ff
    bne @active
    lda #$2d
    bne @active_ready
@active:
    clc
    adc #1
@active_ready:
    sta SCREEN+925
    lda error_code
    ldx #11
    jsr byte_to_status
    lda packed_total_hi
    jsr nibble_to_screen
    sta SCREEN+937
    lda packed_total_lo
    ldx #18
    jsr byte_to_status
    lda success_count
    ldx #32
    jsr byte_to_status
    lda failure_count
    ldx #37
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
    and #$0f
    cmp #10
    bcc @digit
    sec
    sbc #9
    rts
@digit:
    clc
    adc #$30
    rts
save_host:
    lda $d020
    sta old_border
    lda $d021
    sta old_background
    lda $0286
    sta old_text_color
    lda SRC_LO
    sta old_fb
    lda SRC_HI
    sta old_fc
    lda DST_LO
    sta old_fd
    lda DST_HI
    sta old_fe
    rts
install_display:
    lda #0
    sta $d020
    sta $d021
    lda #1
    sta $0286
    lda #$93
    jsr $ffd2
    ldx #0
@color_loop:
    lda #1
    sta COLOR,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$300,x
    inx
    bne @color_loop
    rts
exit_program:
    lda old_border
    sta $d020
    lda old_background
    sta $d021
    lda old_text_color
    sta $0286
    lda old_fb
    sta SRC_LO
    lda old_fc
    sta SRC_HI
    lda old_fd
    sta DST_LO
    lda old_fe
    sta DST_HI
    lda #$93
    jsr $ffd2
    rts
asset_address_lo:
!byte <asset_a,<asset_b,<asset_bad
!ifdef TEST {
!byte <adversarial_0,<adversarial_1,<adversarial_2,<adversarial_3,<adversarial_4,<adversarial_5,<adversarial_6,<adversarial_7
}
asset_address_hi:
!byte >asset_a,>asset_b,>asset_bad
!ifdef TEST {
!byte >adversarial_0,>adversarial_1,>adversarial_2,>adversarial_3,>adversarial_4,>adversarial_5,>adversarial_6,>adversarial_7
}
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
    !byte 40, $ff
    !byte 1, $ef
    !byte 40, $ff
    !byte 1, $fb
    !byte 40, $ff
    !byte 1, $f7
    !byte 40, $ff
    !byte 30, $ff
script_end:
}
test_joy:   !byte $ff
adv_index: !byte 0
adv_results: !fill 8,0
selected_asset:    !byte 0
active_asset:      !byte $ff
error_code:        !byte 0
expected_checksum: !byte 0
actual_checksum:   !byte 0
packed_left_lo:    !byte 0
packed_left_hi:    !byte 0
packed_total_lo:   !byte 0
packed_total_hi:   !byte 0
output_left_lo:    !byte 0
output_left_hi:    !byte 0
copy_left_lo:      !byte 0
copy_left_hi:      !byte 0
token_left:        !byte 0
token_value:       !byte 0
success_count:     !byte 0
failure_count:     !byte 0
joy_current:       !byte 0
joy_previous:      !byte 0
joy_edge:          !byte 0
old_border:        !byte 0
old_background:    !byte 0
old_text_color:    !byte 0
old_fb:            !byte 0
old_fc:            !byte 0
old_fd:            !byte 0
old_fe:            !byte 0
!source "src/rle_assets.inc"   ; generated by rle_forge.py
