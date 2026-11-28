"""Chapter 20 sources: the first edition's Front Desk (ed1) and the second edition's (ed2).

ed2 changes only the storage layer:
  * load reads at most RECORD_SIZE bytes through OPEN/CHKIN/CHRIN into a staging buffer,
    checks the load address, the length (EOF exactly on the last byte) and the record,
    and only then copies it over the live record; a bad file leaves the live data alone;
  * save writes a temporary file, asks the drive's error channel whether that worked,
    and only then scratches the old file and renames the new one into place;
  * a missing file and a rejected file give different messages; a failed save shows
    the drive's two-digit status.
Both get the same test hook: -DTEST=n feeds a per-frame script of joystick bytes and keys."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ROOT  # noqa: E402

ED1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch20_front_desk/front_desk.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


def cut(s, start, end, new):
    i = s.index(start)
    j = s.index(end, i)
    return s[:i] + new + s[j:]


TEST_HOOK = """tick:               !byte 0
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
"""


def add_test(src, name):
    src = rep(src, '!to "front_desk.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    src = rep(src, "JOY2            = $dc00", "!ifdef TEST {\nJOY2            = test_joy\n} else {\nJOY2            = $dc00\n}")
    src = rep(src, "main_loop:\n    jsr wait_frame\n", "main_loop:\n    jsr wait_frame\n!ifdef TEST {\n    jsr test_feed\n}\n")
    src = rep(src, "front_state:        !byte $ff", TEST_HOOK + "front_state:        !byte $ff")
    return src


def ed1_source():
    return add_test(ED1, "front_desk_ed1")


STORAGE = r"""validate_staging:           ; C=0 only if the staged bytes are a complete, consistent record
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

"""

CHOOSE = r"""choose_save:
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

"""


def ed2_source(test_name="front_desk"):
    s = ED1
    s = rep(s, "SAVE            = $ffd8", "SAVE            = $ffd8\nOPEN            = $ffc0\nCLOSE           = $ffc3\n"
              "CHKIN           = $ffc6\nCLRCHN          = $ffcc\nCHRIN           = $ffcf\nREADST          = $ffb7")
    s = rep(s, "MSG_BAD_RECORD  = 5", "MSG_BAD_RECORD  = 5\nMSG_NO_FILE     = 6")
    s = cut(s, "choose_save:", "update_options:", CHOOSE)
    s = cut(s, "validate_record:", "invalidate_screen:", STORAGE)
    s = rep(s, "    lda #<(SCREEN+410)\n    sta ZP_DEST_LO\n    lda #>(SCREEN+410)\n    sta ZP_DEST_HI\n    jmp copy_twenty\n",
            "    lda #<(SCREEN+410)\n    sta ZP_DEST_LO\n    lda #>(SCREEN+410)\n    sta ZP_DEST_HI\n    jsr copy_twenty\n"
            "    lda message_kind\n    cmp #MSG_SAVE_ERROR\n    bne @done\n    lda drive_status        ; the drive's own verdict\n"
            "    sta SCREEN+425\n    lda drive_status+1\n    sta SCREEN+426\n@done:\n    rts\n")
    s = rep(s, 'message_save_error: !scr "     save error     "', 'message_save_error: !scr "  save failed: ..   "')
    s = rep(s, 'message_bad_record: !scr " record invalidated "',
            'message_bad_record: !scr "  record rejected   "\nmessage_no_file:    !scr " no saved data found "')
    s = rep(s, "    !byte <message_save_error,<message_loaded,<message_bad_record",
            "    !byte <message_save_error,<message_loaded,<message_bad_record,<message_no_file")
    s = rep(s, "    !byte >message_save_error,>message_loaded,>message_bad_record",
            "    !byte >message_save_error,>message_loaded,>message_bad_record,>message_no_file")
    s = rep(s, 'filename:\n    !pet "frontdesk.dat"\nfilename_end:\n',
            'read_name:       !pet "frontdesk.dat,p,r"\nread_name_end:\n'
            'tmp_name:        !pet "frontdesk.tmp"\ntmp_name_end:\n'
            'cmd_scratch_tmp: !pet "s0:frontdesk.tmp"\ncmd_scratch_tmp_end:\n'
            'cmd_scratch_dat: !pet "s0:frontdesk.dat"\ncmd_scratch_dat_end:\n'
            'cmd_rename:      !pet "r0:frontdesk.dat=frontdesk.tmp"\ncmd_rename_end:\n')
    s = rep(s, "record_end:\n", "record_end:\n\ndrive_status:       !byte 0,0\nload_result:        !byte 0\n"
              "load_address:       !byte 0,0\nload_count:         !byte 0\nstaging:            !fill record_end-record_data,0\n")
    # three small screen fixes found in the screenshots
    s = rep(s, "@eligible:\n    lda #$20\n", "@eligible:\n    lda #$2d                ; '-' marks an empty initial\n")
    s = rep(s, "    ldx initials_cursor\n    lda #$20\n    sta candidate_initials,x", "    ldx initials_cursor\n    lda #$2d\n    sta candidate_initials,x")
    s = rep(s, 'initials_prompt: !scr "   initials: ___    "', 'initials_prompt: !scr "   initials:        "')
    s = rep(s, "    sta SCREEN+376\n", "    sta SCREEN+373\n")
    s = rep(s, "    sta SCREEN+377\n", "    sta SCREEN+374\n")
    s = rep(s, "    sta SCREEN+378\n", "    sta SCREEN+375\n")
    s = rep(s, "    lda #$2a\n    sta SCREEN+38\n", "    lda #$2a\n    sta SCREEN+39               ; after the header, not over its last letter\n")
    assert "validate_record" not in s and "prepare_filename" not in s, "stale reference"
    return add_test(s, test_name)
