!cpu 6510
!to "build/front_desk.prg", cbm

; FRONT DESK
; Chapter 20 mini-project for the Commodore 64.
; ACME-compatible source, BASIC-launched with RUN.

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
VIC_D011        = $d011
VIC_D016        = $d016
VIC_D018        = $d018
VIC_BORDER      = $d020
VIC_BG          = $d021
RASTER          = $d012
GETIN           = $ffe4
STOP_SCAN       = $ffe1
SETLFS          = $ffba
SETNAM          = $ffbd
LOAD            = $ffd5
SAVE            = $ffd8
OPEN            = $ffc0
CLOSE           = $ffc3
CHKIN           = $ffc6
CLRCHN          = $ffcc
CHRIN           = $ffcf
READST          = $ffb7

STATE_MENU      = 0
STATE_OPTIONS   = 1
STATE_SCORES    = 2
STATE_INITIALS  = 3
STATE_MESSAGE   = 4

DIR_UP          = 1
DIR_DOWN        = 2
DIR_LEFT        = 4
DIR_RIGHT       = 8
BUTTON_FIRE     = 16

MENU_COUNT      = 6
OPTION_COUNT    = 3
SCORE_COUNT     = 5
INITIAL_COUNT   = 3
MESSAGE_DELAY   = 100
DEVICE_NUMBER   = 8

MSG_ACCEPTED    = 0
MSG_NOT_RANKED  = 1
MSG_SAVED       = 2
MSG_SAVE_ERROR  = 3
MSG_LOADED      = 4
MSG_BAD_RECORD  = 5
MSG_NO_FILE     = 6

ZP_SOURCE_LO    = $fb
ZP_SOURCE_HI    = $fc
ZP_DEST_LO      = $fd
ZP_DEST_HI      = $fe

start:
    jsr acquire_host
    jsr configure_machine
    jsr install_defaults
    lda #STATE_MENU
    jsr set_state

main_loop:
    jsr wait_frame
!ifdef TEST {
    jsr test_feed
}
    jsr snapshot_input
    jsr dispatch_state
    jsr render_if_dirty
    lda exit_requested
    bne release
    jsr STOP_SCAN
    bne main_loop

release:
    lda old_d011
    sta VIC_D011
    lda old_d016
    sta VIC_D016
    lda old_d018
    sta VIC_D018
    lda old_border
    sta VIC_BORDER
    lda old_background
    sta VIC_BG
    lda old_zp_fb
    sta ZP_SOURCE_LO
    lda old_zp_fc
    sta ZP_SOURCE_HI
    lda old_zp_fd
    sta ZP_DEST_LO
    lda old_zp_fe
    sta ZP_DEST_HI
    rts

acquire_host:
    lda VIC_D011
    sta old_d011
    lda VIC_D016
    sta old_d016
    lda VIC_D018
    sta old_d018
    lda VIC_BORDER
    sta old_border
    lda VIC_BG
    sta old_background
    lda ZP_SOURCE_LO
    sta old_zp_fb
    lda ZP_SOURCE_HI
    sta old_zp_fc
    lda ZP_DEST_LO
    sta old_zp_fd
    lda ZP_DEST_HI
    sta old_zp_fe
    rts

configure_machine:
    lda #$14
    sta VIC_D018
    lda #0
    sta VIC_BORDER
    sta VIC_BG
    sta joy_now
    sta joy_previous
    sta input_edges
    sta exit_requested
    sta record_dirty
    sta candidate_score_lo
    sta candidate_score_hi
    lda #$ff
    sta front_state
    rts

wait_frame:
@leave:
    lda RASTER
    cmp #250
    beq @leave
@reach:
    lda RASTER
    cmp #250
    bne @reach
    rts

snapshot_input:
    lda JOY2
    eor #$ff
    and #$1f
    sta joy_now
    lda joy_previous
    eor #$ff
    and joy_now
    sta input_edges
    lda joy_now
    sta joy_previous
    rts

dispatch_state:
    ldx front_state
    lda update_vectors_lo,x
    sta ZP_SOURCE_LO
    lda update_vectors_hi,x
    sta ZP_SOURCE_HI
    jmp (ZP_SOURCE_LO)

set_state:
    cmp front_state
    beq @done
    sta front_state
    lda #1
    sta screen_dirty
@done:
    rts

update_menu:
    lda input_edges
    and #DIR_UP
    beq @down
    lda menu_cursor
    bne @up_one
    lda #MENU_COUNT
    sta menu_cursor
@up_one:
    dec menu_cursor
    jsr invalidate_screen
@down:
    lda input_edges
    and #DIR_DOWN
    beq @fire
    inc menu_cursor
    lda menu_cursor
    cmp #MENU_COUNT
    bcc @down_done
    lda #0
    sta menu_cursor
@down_done:
    jsr invalidate_screen
@fire:
    lda input_edges
    and #BUTTON_FIRE
    beq @done
    jsr activate_menu_item
@done:
    rts

activate_menu_item:
    lda menu_cursor
    bne @item_1
    jmp start_demo_score
@item_1:
    cmp #1
    bne @item_2
    jmp open_options
@item_2:
    cmp #2
    bne @item_3
    jmp open_scores
@item_3:
    cmp #3
    bne @item_4
    jmp choose_save
@item_4:
    cmp #4
    bne @exit
    jmp choose_load
@exit:
    lda #1
    sta exit_requested
    rts

open_options:
    lda #0
    sta option_cursor
    lda #STATE_OPTIONS
    jmp set_state

open_scores:
    lda #STATE_SCORES
    jmp set_state

choose_save:
    jsr save_record
    bcs @failed
    lda #0
    sta record_dirty
    lda #MSG_SAVED
    jmp show_message
@failed:
    lda #MSG_SAVE_ERROR
    jmp show_message

choose_load:
    jsr load_record         ; read and stage; the live record is not touched
    lda load_result
    beq @staged
    cmp #1
    beq @no_file
@rejected:
    lda #MSG_BAD_RECORD     ; the live record is still exactly what it was
    jmp show_message
@staged:
    jsr validate_staging
    bcs @rejected
    jsr commit_staging      ; only a complete, valid record is published
    lda #0
    sta record_dirty
    lda #MSG_LOADED
    jmp show_message
@no_file:
    lda #MSG_NO_FILE
    jmp show_message

update_options:
    lda input_edges
    and #DIR_UP
    beq @down
    lda option_cursor
    bne @up_one
    lda #OPTION_COUNT
    sta option_cursor
@up_one:
    dec option_cursor
    jsr invalidate_screen
@down:
    lda input_edges
    and #DIR_DOWN
    beq @left
    inc option_cursor
    lda option_cursor
    cmp #OPTION_COUNT
    bcc @down_done
    lda #0
    sta option_cursor
@down_done:
    jsr invalidate_screen
@left:
    lda input_edges
    and #DIR_LEFT
    beq @right
    lda #$ff
    jsr change_option
@right:
    lda input_edges
    and #DIR_RIGHT
    beq @fire
    lda #1
    jsr change_option
@fire:
    lda input_edges
    and #BUTTON_FIRE
    beq @done
    lda #STATE_MENU
    jsr set_state
@done:
    rts

change_option:
    sta option_delta
    ldx option_cursor
    cpx #0
    bne @sound
    lda difficulty
    clc
    adc option_delta
    bpl @difficulty_nonnegative
    lda #2
@difficulty_nonnegative:
    cmp #3
    bcc @store_difficulty
    lda #0
@store_difficulty:
    sta difficulty
    jmp @changed
@sound:
    cpx #1
    bne @controls
    lda sound_enabled
    eor #1
    sta sound_enabled
    jmp @changed
@controls:
    lda control_scheme
    eor #1
    sta control_scheme
@changed:
    lda #1
    sta record_dirty
    jmp invalidate_screen

update_scores:
    lda input_edges
    and #BUTTON_FIRE
    beq @done
    lda #STATE_MENU
    jsr set_state
@done:
    rts

start_demo_score:
    jsr advance_candidate_score
    jsr find_insert_rank
    bcc @eligible
    lda #MSG_NOT_RANKED
    jmp show_message
@eligible:
    lda #$2d                ; '-' marks an empty initial
    sta candidate_initials
    sta candidate_initials+1
    sta candidate_initials+2
    lda #0
    sta initials_cursor
    lda #STATE_INITIALS
    jmp set_state

advance_candidate_score:
    lda candidate_score_hi
    cmp #$99
    bne @increment
    lda #0
    sta candidate_score_hi
@increment:
    lda candidate_score_hi
    and #$0f
    cmp #9
    bcc @simple
    lda candidate_score_hi
    clc
    adc #7
    sta candidate_score_hi
    rts
@simple:
    inc candidate_score_hi
    rts

update_initials:
    jsr GETIN
    beq @done
    cmp #$14
    beq @backspace
    cmp #$0d
    beq @return
    cmp #'A'
    bcc @done
    cmp #'Z'+1
    bcs @done
    ldx initials_cursor
    cpx #INITIAL_COUNT
    bcs @done
    and #$3f
    sta candidate_initials,x
    inc initials_cursor
    jsr invalidate_screen
    rts
@backspace:
    lda initials_cursor
    beq @done
    dec initials_cursor
    ldx initials_cursor
    lda #$2d
    sta candidate_initials,x
    jsr invalidate_screen
    rts
@return:
    lda initials_cursor
    cmp #INITIAL_COUNT
    bne @done
    jsr insert_candidate
@done:
    rts

insert_candidate:
    jsr find_insert_rank
    bcs @not_ranked
    stx insert_rank
    ldy #SCORE_COUNT-1
@shift:
    cpy insert_rank
    beq @store
    tya
    tax
    dex
    lda score_hi,x
    sta score_hi,y
    lda score_lo,x
    sta score_lo,y
    lda initials_0,x
    sta initials_0,y
    lda initials_1,x
    sta initials_1,y
    lda initials_2,x
    sta initials_2,y
    dey
    jmp @shift
@store:
    ldx insert_rank
    lda candidate_score_hi
    sta score_hi,x
    lda candidate_score_lo
    sta score_lo,x
    lda candidate_initials
    sta initials_0,x
    lda candidate_initials+1
    sta initials_1,x
    lda candidate_initials+2
    sta initials_2,x
    lda #1
    sta record_dirty
    lda #MSG_ACCEPTED
    jmp show_message
@not_ranked:
    lda #MSG_NOT_RANKED
    jmp show_message

find_insert_rank:
    ldx #0
@scan:
    lda candidate_score_hi
    cmp score_hi,x
    bcc @next
    bne @found
    lda candidate_score_lo
    cmp score_lo,x
    bcc @next
@found:
    clc
    rts
@next:
    inx
    cpx #SCORE_COUNT
    bne @scan
    sec
    rts

show_message:
    sta message_kind
    lda #MESSAGE_DELAY
    sta message_timer
    lda #STATE_MESSAGE
    jmp set_state

update_message:
    lda input_edges
    and #BUTTON_FIRE
    bne @return_menu
    lda message_timer
    beq @return_menu
    dec message_timer
    rts
@return_menu:
    lda #STATE_MENU
    jmp set_state

install_defaults:
    lda #'F'
    sta record_magic
    lda #'D'
    sta record_magic+1
    lda #'2'
    sta record_magic+2
    lda #'0'
    sta record_magic+3
    lda #1
    sta record_version
    lda #RECORD_PAYLOAD_SIZE
    sta record_length
    lda #1
    sta difficulty
    sta sound_enabled
    lda #0
    sta control_scheme
    ldx #0
@scores:
    lda default_score_hi,x
    sta score_hi,x
    lda #0
    sta score_lo,x
    lda default_initials_0,x
    sta initials_0,x
    lda default_initials_1,x
    sta initials_1,x
    lda default_initials_2,x
    sta initials_2,x
    inx
    cpx #SCORE_COUNT
    bne @scores
    jsr update_checksum
    lda #0
    sta record_dirty
    rts

update_checksum:
    lda #0
    ldx #0
@xor:
    eor record_data,x
    inx
    cpx #RECORD_SIZE-1
    bne @xor
    sta record_checksum
    rts

validate_staging:           ; C=0 only if the staged bytes are a complete, consistent record
    lda staging+0
    cmp #'F'
    bne @bad
    lda staging+1
    cmp #'D'
    bne @bad
    lda staging+2
    cmp #'2'
    bne @bad
    lda staging+3
    cmp #'0'
    bne @bad
    lda staging+(record_version-record_data)
    cmp #1
    bne @bad
    lda staging+(record_length-record_data)
    cmp #RECORD_PAYLOAD_SIZE
    bne @bad
    lda #0
    ldx #0
@xor:
    eor staging,x
    inx
    cpx #RECORD_SIZE-1
    bne @xor
    cmp staging+RECORD_SIZE-1
    bne @bad
    lda staging+(difficulty-record_data)
    cmp #3
    bcs @bad
    lda staging+(sound_enabled-record_data)
    cmp #2
    bcs @bad
    lda staging+(control_scheme-record_data)
    cmp #2
    bcs @bad
    clc
    rts
@bad:
    sec
    rts

commit_staging:             ; publish: the only place loaded bytes reach the live record
    ldx #RECORD_SIZE-1
@copy:
    lda staging,x
    sta record_data,x
    dex
    bpl @copy
    rts

; ---- the drive's error channel ------------------------------------------------------------
; drive_command: A/X/Y = SETNAM length and address (A=0: no command, just ask).
; Opens channel 15 (which sends the command), reads the status into drive_status.
; C=0 for status 00-19 (fine or informational), C=1 for 20-99 or no drive.
drive_command:
    jsr SETNAM
    lda #15
    ldx #DEVICE_NUMBER
    ldy #15
    jsr SETLFS
    jsr OPEN
    bcs @no_drive
    jsr read_status_15
    php
    lda #15
    jsr CLOSE
    plp
    rts
@no_drive:
    sec
    rts

read_status_15:             ; logical file 15 must be open
    lda #'9'
    sta drive_status
    sta drive_status+1
    ldx #15
    jsr CHKIN
    bcs @failed
    jsr CHRIN
    sta drive_status
    jsr CHRIN
    sta drive_status+1
@drain:                     ; read the rest of "nn,text,tt,ss" up to the RETURN
    jsr READST
    bne @end
    jsr CHRIN
    cmp #$0d
    bne @drain
@end:
    jsr CLRCHN
    lda drive_status
    cmp #'2'                ; C=1 for 20-99
    rts
@failed:
    jsr CLRCHN
    sec
    rts

; ---- save: write a new file, check it, and only then replace the old one ----------------------
save_record:
    jsr update_checksum
    lda #cmd_scratch_tmp_end-cmd_scratch_tmp
    ldx #<cmd_scratch_tmp
    ldy #>cmd_scratch_tmp
    jsr drive_command       ; remove a temporary file left by an interrupted save
    bcs @failed
    lda #tmp_name_end-tmp_name
    ldx #<tmp_name
    ldy #>tmp_name
    jsr SETNAM
    lda #1
    ldx #DEVICE_NUMBER
    ldy #1
    jsr SETLFS
    lda #<record_data
    sta ZP_SOURCE_LO
    lda #>record_data
    sta ZP_SOURCE_HI
    lda #ZP_SOURCE_LO
    ldx #<record_end
    ldy #>record_end
    jsr SAVE
    bcs @failed             ; the KERNAL reports only "no device" and similar
    lda #0
    jsr drive_command       ; the drive reports the rest: 26 write protect, 72 disk full ...
    bcs @failed
    lda #cmd_scratch_dat_end-cmd_scratch_dat
    ldx #<cmd_scratch_dat
    ldy #>cmd_scratch_dat
    jsr drive_command       ; the new copy is safe: now the old one may go
    bcs @failed
    lda #cmd_rename_end-cmd_rename
    ldx #<cmd_rename
    ldy #>cmd_rename
    jmp drive_command       ; C from the drive's answer to the rename
@failed:
    sec
    rts

; ---- load: at most RECORD_SIZE bytes, into the staging buffer only -------------------------
; load_result: 0 = staged, complete; 1 = no file (or no drive); 2 = wrong address or length
load_record:
    lda #1
    sta load_result
    lda #0
    jsr SETNAM
    lda #15
    ldx #DEVICE_NUMBER
    ldy #15
    jsr SETLFS
    jsr OPEN                ; the error channel, to hear about the data file
    bcc +
    rts
+
    lda #read_name_end-read_name
    ldx #<read_name
    ldy #>read_name
    jsr SETNAM
    lda #2
    ldx #DEVICE_NUMBER
    ldy #2
    jsr SETLFS
    jsr OPEN
    bcs @close15
    jsr read_status_15      ; 62 FILE NOT FOUND ends it here
    bcs @close_both
    lda #2
    sta load_result
    ldx #2
    jsr CHKIN
    bcs @close_both
    jsr CHRIN
    sta load_address
    jsr READST
    bne @close_both
    jsr CHRIN
    sta load_address+1
    jsr READST
    bne @close_both
    lda #0
    sta load_count
@next:
    jsr CHRIN
    ldx load_count
    sta staging,x
    inc load_count
    jsr READST
    bne @status             ; end of file (or an error) came with this byte
    lda load_count
    cmp #RECORD_SIZE
    bcc @next
    jmp @close_both         ; RECORD_SIZE bytes and still no end: too long
@status:
    cmp #$40                ; end of file and nothing else
    bne @close_both
    lda load_count
    cmp #RECORD_SIZE        ; ... exactly on the last byte of a record
    bne @close_both
    lda load_address
    cmp #<record_data
    bne @close_both
    lda load_address+1
    cmp #>record_data
    bne @close_both
    lda #0
    sta load_result
@close_both:
    jsr CLRCHN
    lda #2
    jsr CLOSE
@close15:
    lda #15
    jsr CLOSE
    rts

invalidate_screen:
    lda #1
    sta screen_dirty
    rts

render_if_dirty:
    lda screen_dirty
    bne @render
    rts
@render:
    lda #0
    sta screen_dirty
    jsr clear_screen
    jsr draw_header
    ldx front_state
    lda render_vectors_lo,x
    sta ZP_SOURCE_LO
    lda render_vectors_hi,x
    sta ZP_SOURCE_HI
    jmp (ZP_SOURCE_LO)

clear_screen:
    lda #$20
    ldx #0
@loop:
    sta SCREEN,x
    sta SCREEN+256,x
    sta SCREEN+512,x
    sta SCREEN+744,x
    lda #11
    sta COLOR_RAM,x
    sta COLOR_RAM+256,x
    sta COLOR_RAM+512,x
    sta COLOR_RAM+744,x
    lda #$20
    inx
    bne @loop
    rts

draw_header:
    lda #<header_text
    sta ZP_SOURCE_LO
    lda #>header_text
    sta ZP_SOURCE_HI
    lda #<SCREEN
    sta ZP_DEST_LO
    lda #>SCREEN
    sta ZP_DEST_HI
    ldy #39
@copy:
    lda (ZP_SOURCE_LO),y
    sta (ZP_DEST_LO),y
    lda #1
    sta COLOR_RAM,y
    dey
    bpl @copy
    rts

render_menu:
    lda #<menu_title
    ldx #>menu_title
    jsr draw_title
    ldx #0
@items:
    lda menu_text_lo,x
    sta ZP_SOURCE_LO
    lda menu_text_hi,x
    sta ZP_SOURCE_HI
    lda menu_dest_lo,x
    sta ZP_DEST_LO
    lda menu_dest_hi,x
    sta ZP_DEST_HI
    jsr copy_twenty
    inx
    cpx #MENU_COUNT
    bne @items
    ldx menu_cursor
    lda menu_cursor_lo,x
    sta ZP_DEST_LO
    lda menu_cursor_hi,x
    sta ZP_DEST_HI
    ldy #0
    lda #$3e
    sta (ZP_DEST_LO),y
    lda record_dirty
    beq @done
    lda #$2a
    sta SCREEN+39               ; after the header, not over its last letter
@done:
    rts

render_options:
    lda #<options_title
    ldx #>options_title
    jsr draw_title
    lda #<option_line_0
    sta ZP_SOURCE_LO
    lda #>option_line_0
    sta ZP_SOURCE_HI
    lda #<(SCREEN+280)
    sta ZP_DEST_LO
    lda #>(SCREEN+280)
    sta ZP_DEST_HI
    jsr copy_twenty
    lda #<option_line_1
    sta ZP_SOURCE_LO
    lda #>option_line_1
    sta ZP_SOURCE_HI
    lda #<(SCREEN+360)
    sta ZP_DEST_LO
    lda #>(SCREEN+360)
    sta ZP_DEST_HI
    jsr copy_twenty
    lda #<option_line_2
    sta ZP_SOURCE_LO
    lda #>option_line_2
    sta ZP_SOURCE_HI
    lda #<(SCREEN+440)
    sta ZP_DEST_LO
    lda #>(SCREEN+440)
    sta ZP_DEST_HI
    jsr copy_twenty
    jsr draw_option_values
    ldx option_cursor
    lda option_cursor_lo,x
    sta ZP_DEST_LO
    lda option_cursor_hi,x
    sta ZP_DEST_HI
    ldy #0
    lda #$3e
    sta (ZP_DEST_LO),y
    rts

draw_option_values:
    ldx difficulty
    lda difficulty_labels_lo,x
    sta ZP_SOURCE_LO
    lda difficulty_labels_hi,x
    sta ZP_SOURCE_HI
    lda #<(SCREEN+295)
    sta ZP_DEST_LO
    lda #>(SCREEN+295)
    sta ZP_DEST_HI
    jsr copy_five
    ldx sound_enabled
    lda toggle_labels_lo,x
    sta ZP_SOURCE_LO
    lda toggle_labels_hi,x
    sta ZP_SOURCE_HI
    lda #<(SCREEN+375)
    sta ZP_DEST_LO
    lda #>(SCREEN+375)
    sta ZP_DEST_HI
    jsr copy_five
    ldx control_scheme
    lda control_labels_lo,x
    sta ZP_SOURCE_LO
    lda control_labels_hi,x
    sta ZP_SOURCE_HI
    lda #<(SCREEN+455)
    sta ZP_DEST_LO
    lda #>(SCREEN+455)
    sta ZP_DEST_HI
    jmp copy_five

render_scores:
    lda #<scores_title
    ldx #>scores_title
    jsr draw_title
    ldx #0
@rows:
    stx render_index
    lda score_row_lo,x
    sta ZP_DEST_LO
    lda score_row_hi,x
    sta ZP_DEST_HI
    jsr draw_score_row
    ldx render_index
    inx
    cpx #SCORE_COUNT
    bne @rows
    rts

draw_score_row:
    ldx render_index
    txa
    clc
    adc #$31
    ldy #0
    sta (ZP_DEST_LO),y
    lda #$2e
    iny
    sta (ZP_DEST_LO),y
    lda initials_0,x
    ldy #4
    sta (ZP_DEST_LO),y
    lda initials_1,x
    iny
    sta (ZP_DEST_LO),y
    lda initials_2,x
    iny
    sta (ZP_DEST_LO),y
    lda score_hi,x
    ldy #11
    jsr write_bcd_pair
    ldx render_index
    lda score_lo,x
    ldy #13
    jmp write_bcd_pair

render_initials:
    lda #<initials_title
    ldx #>initials_title
    jsr draw_title
    lda #<initials_prompt
    sta ZP_SOURCE_LO
    lda #>initials_prompt
    sta ZP_SOURCE_HI
    lda #<(SCREEN+360)
    sta ZP_DEST_LO
    lda #>(SCREEN+360)
    sta ZP_DEST_HI
    jsr copy_twenty
    lda candidate_initials
    sta SCREEN+373
    lda candidate_initials+1
    sta SCREEN+374
    lda candidate_initials+2
    sta SCREEN+375
    lda candidate_score_hi
    ldy #0
    lda #<(SCREEN+455)
    sta ZP_DEST_LO
    lda #>(SCREEN+455)
    sta ZP_DEST_HI
    lda candidate_score_hi
    jsr write_bcd_pair
    lda candidate_score_lo
    ldy #2
    jmp write_bcd_pair

render_message:
    lda #<message_title
    ldx #>message_title
    jsr draw_title
    ldx message_kind
    lda message_text_lo,x
    sta ZP_SOURCE_LO
    lda message_text_hi,x
    sta ZP_SOURCE_HI
    lda #<(SCREEN+410)
    sta ZP_DEST_LO
    lda #>(SCREEN+410)
    sta ZP_DEST_HI
    jsr copy_twenty
    lda message_kind
    cmp #MSG_SAVE_ERROR
    bne @done
    lda drive_status        ; the drive's own verdict
    sta SCREEN+425
    lda drive_status+1
    sta SCREEN+426
@done:
    rts

draw_title:
    sta ZP_SOURCE_LO
    stx ZP_SOURCE_HI
    lda #<(SCREEN+90)
    sta ZP_DEST_LO
    lda #>(SCREEN+90)
    sta ZP_DEST_HI
    jmp copy_twenty

copy_twenty:
    ldy #19
@copy:
    lda (ZP_SOURCE_LO),y
    sta (ZP_DEST_LO),y
    dey
    bpl @copy
    rts

copy_five:
    ldy #4
@copy:
    lda (ZP_SOURCE_LO),y
    sta (ZP_DEST_LO),y
    dey
    bpl @copy
    rts

write_bcd_pair:
    pha
    and #$0f
    ora #$30
    sta digit_low
    pla
    lsr
    lsr
    lsr
    lsr
    ora #$30
    sta (ZP_DEST_LO),y
    iny
    lda digit_low
    sta (ZP_DEST_LO),y
    rts

header_text:
    !scr "front desk menu options records storage "
menu_title:
    !scr "     main menu      "
options_title:
    !scr "      options       "
scores_title:
    !scr "     high scores    "
initials_title:
    !scr "    enter initials  "
message_title:
    !scr "       status       "

menu_item_0: !scr "   post demo score  "
menu_item_1: !scr "   edit options     "
menu_item_2: !scr "   view high scores "
menu_item_3: !scr "   save data        "
menu_item_4: !scr "   load data        "
menu_item_5: !scr "   exit to basic    "

option_line_0: !scr "   difficulty       "
option_line_1: !scr "   sound            "
option_line_2: !scr "   controls         "
initials_prompt: !scr "   initials:        "

difficulty_easy: !scr "easy "
difficulty_normal: !scr "norm "
difficulty_hard: !scr "hard "
toggle_off: !scr "off  "
toggle_on: !scr "on   "
control_joy: !scr "joy2 "
control_keys: !scr "keys "

message_accepted: !scr "   score accepted   "
message_not_ranked: !scr "  score not ranked  "
message_saved: !scr "     data saved     "
message_save_error: !scr "  save failed: ..   "
message_loaded: !scr "     data loaded    "
message_bad_record: !scr "  record rejected   "
message_no_file:    !scr " no saved data found "

read_name:       !pet "frontdesk.dat,p,r"
read_name_end:
tmp_name:        !pet "frontdesk.tmp"
tmp_name_end:
cmd_scratch_tmp: !pet "s0:frontdesk.tmp"
cmd_scratch_tmp_end:
cmd_scratch_dat: !pet "s0:frontdesk.dat"
cmd_scratch_dat_end:
cmd_rename:      !pet "r0:frontdesk.dat=frontdesk.tmp"
cmd_rename_end:

update_vectors_lo:
    !byte <update_menu,<update_options,<update_scores
    !byte <update_initials,<update_message
update_vectors_hi:
    !byte >update_menu,>update_options,>update_scores
    !byte >update_initials,>update_message
render_vectors_lo:
    !byte <render_menu,<render_options,<render_scores
    !byte <render_initials,<render_message
render_vectors_hi:
    !byte >render_menu,>render_options,>render_scores
    !byte >render_initials,>render_message

menu_text_lo:
    !byte <menu_item_0,<menu_item_1,<menu_item_2
    !byte <menu_item_3,<menu_item_4,<menu_item_5
menu_text_hi:
    !byte >menu_item_0,>menu_item_1,>menu_item_2
    !byte >menu_item_3,>menu_item_4,>menu_item_5
menu_dest_lo:
    !byte <(SCREEN+240),<(SCREEN+320),<(SCREEN+400)
    !byte <(SCREEN+480),<(SCREEN+560),<(SCREEN+640)
menu_dest_hi:
    !byte >(SCREEN+240),>(SCREEN+320),>(SCREEN+400)
    !byte >(SCREEN+480),>(SCREEN+560),>(SCREEN+640)
menu_cursor_lo:
    !byte <(SCREEN+240),<(SCREEN+320),<(SCREEN+400)
    !byte <(SCREEN+480),<(SCREEN+560),<(SCREEN+640)
menu_cursor_hi:
    !byte >(SCREEN+240),>(SCREEN+320),>(SCREEN+400)
    !byte >(SCREEN+480),>(SCREEN+560),>(SCREEN+640)
option_cursor_lo:
    !byte <(SCREEN+280),<(SCREEN+360),<(SCREEN+440)
option_cursor_hi:
    !byte >(SCREEN+280),>(SCREEN+360),>(SCREEN+440)
score_row_lo:
    !byte <(SCREEN+240),<(SCREEN+320),<(SCREEN+400)
    !byte <(SCREEN+480),<(SCREEN+560)
score_row_hi:
    !byte >(SCREEN+240),>(SCREEN+320),>(SCREEN+400)
    !byte >(SCREEN+480),>(SCREEN+560)

difficulty_labels_lo:
    !byte <difficulty_easy,<difficulty_normal,<difficulty_hard
difficulty_labels_hi:
    !byte >difficulty_easy,>difficulty_normal,>difficulty_hard
toggle_labels_lo:
    !byte <toggle_off,<toggle_on
toggle_labels_hi:
    !byte >toggle_off,>toggle_on
control_labels_lo:
    !byte <control_joy,<control_keys
control_labels_hi:
    !byte >control_joy,>control_keys
message_text_lo:
    !byte <message_accepted,<message_not_ranked,<message_saved
    !byte <message_save_error,<message_loaded,<message_bad_record,<message_no_file
message_text_hi:
    !byte >message_accepted,>message_not_ranked,>message_saved
    !byte >message_save_error,>message_loaded,>message_bad_record,>message_no_file

default_score_hi:
    !byte $05,$04,$03,$02,$01
default_initials_0:
    !scr "acbdc"
default_initials_1:
    !scr "cmiep"
default_initials_2:
    !scr "eotvu"

tick:               !byte 0
test_joy:           !byte $ff
!ifdef TEST {
; ---- test only: a script of joystick bytes ($80-$ff) and keys ($00-$7f), one per frame ----
test_feed:
    ldx tick
    cpx #script_end-script
    bcs @idle
    inc tick
    lda script,x
    bmi @joy
    ldy $c6                 ; a key: append it to the KERNAL keyboard buffer
    sta $0277,y
    inc $c6
@idle:
    lda #$ff
@joy:
    sta test_joy
    rts
!macro press .v { !byte .v, $ff, $ff }
UP = $fe
DOWN = $fd
LEFT = $fb
RIGHT = $f7
FIRE = $ef
script:
!if TEST = 1 {              ; a whole session
    !fill 10, $ff
    +press FIRE             ; post demo score -> initials
    !fill 12, $ff
    !byte 'A', $ff, 'C', $ff, 'E', $ff
    !fill 12, $ff
    !byte $0d               ; RETURN -> score accepted
    !fill 12, $ff
    +press FIRE
    +press DOWN
    +press FIRE             ; options
    +press RIGHT            ; normal -> hard
    +press DOWN
    +press RIGHT            ; sound on -> off
    !fill 12, $ff
    +press FIRE
    +press DOWN
    +press DOWN
    +press FIRE             ; save
    !fill 12, $ff
    +press FIRE
    +press UP
    +press UP
    +press FIRE             ; options
    +press LEFT
    +press LEFT             ; hard -> easy
    +press DOWN
    +press RIGHT            ; sound off -> on
    +press FIRE
    !fill 12, $ff           ; the menu, marked dirty
    +press DOWN
    +press DOWN
    +press DOWN
    +press FIRE             ; load
    !fill 12, $ff
    +press FIRE
    +press UP
    +press UP
    +press FIRE             ; high scores
    !fill 12, $ff
    +press FIRE
    +press UP
    +press FIRE             ; options again
    !fill 12, $ff
    +press FIRE
}
!if TEST = 2 {              ; set HARD in memory, then load
    !fill 10, $ff
    +press DOWN
    +press FIRE
    +press RIGHT
    +press FIRE
    +press DOWN
    +press DOWN
    +press DOWN
    +press FIRE             ; load
    !fill 30, $ff
    +press FIRE
    !fill 12, $ff
    +press UP
    +press UP
    +press UP
    +press FIRE             ; options
    !fill 12, $ff
}
!if TEST = 3 {              ; save the defaults
    !fill 10, $ff
    +press DOWN
    +press DOWN
    +press DOWN
    +press FIRE             ; save
    !fill 30, $ff
    +press FIRE
    !fill 10, $ff
}
script_end:
}
front_state:        !byte $ff
menu_cursor:        !byte 0
option_cursor:      !byte 0
joy_now:            !byte 0
joy_previous:       !byte 0
input_edges:        !byte 0
screen_dirty:       !byte 0
exit_requested:     !byte 0
record_dirty:       !byte 0
option_delta:       !byte 0
message_kind:       !byte 0
message_timer:      !byte 0
candidate_score_lo: !byte 0
candidate_score_hi: !byte 0
candidate_initials: !fill 3,$20
initials_cursor:    !byte 0
insert_rank:        !byte 0
render_index:       !byte 0
digit_low:          !byte 0

old_d011:           !byte 0
old_d016:           !byte 0
old_d018:           !byte 0
old_border:         !byte 0
old_background:     !byte 0
old_zp_fb:          !byte 0
old_zp_fc:          !byte 0
old_zp_fd:          !byte 0
old_zp_fe:          !byte 0

record_data:
record_magic:       !fill 4,0
record_version:     !byte 0
record_length:      !byte 0
record_payload:
difficulty:         !byte 0
sound_enabled:      !byte 0
control_scheme:     !byte 0
score_hi:           !fill SCORE_COUNT,0
score_lo:           !fill SCORE_COUNT,0
initials_0:         !fill SCORE_COUNT,0
initials_1:         !fill SCORE_COUNT,0
initials_2:         !fill SCORE_COUNT,0
record_checksum:    !byte 0
record_end:

drive_status:       !byte 0,0
load_result:        !byte 0
load_address:       !byte 0,0
load_count:         !byte 0
staging:            !fill record_end-record_data,0

RECORD_PAYLOAD_SIZE = record_checksum-record_payload
RECORD_SIZE = record_end-record_data
