!to "build/codes.prg", cbm
!cpu 6510
; codes.asm - the 256 screen codes in a 16 x 16 grid, read by the VIC-II
; in one of four ways.  Build with -DMODE=0..3:
;   0 standard characters, upper case / graphics set
;   1 standard characters, lower / upper case set
;   2 multicolor characters (color RAM 8-15)
;   3 extended background color mode
!ifndef MODE { MODE = 0 }
* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

SCREEN = $0400
COLOR  = $d800
ptr    = $fb
cptr   = $fd

start:
    lda #0
    sta $d020               ; black border
    sta $d021               ; background 0: black
    ldx #0                  ; clear the screen to spaces, color white
-   lda #$20
    sta SCREEN,x
    sta SCREEN+$100,x
    sta SCREEN+$200,x
    sta SCREEN+$2e8,x
    lda #FG
    sta COLOR,x
    sta COLOR+$100,x
    sta COLOR+$200,x
    sta COLOR+$2e8,x
    inx
    bne -
    lda #<(SCREEN+4*40+12)  ; grid origin: row 4, column 12
    sta ptr
    sta cptr
    lda #>(SCREEN+4*40+12)
    sta ptr+1
    lda #>(COLOR+4*40+12)
    sta cptr+1
    ldx #0                  ; X = screen code 0..255
row:
    ldy #0
col:
    txa
    sta (ptr),y
    lda #FG
    sta (cptr),y
    inx
    iny
    cpy #16
    bne col
    clc                     ; next row: +40
    lda ptr
    adc #40
    sta ptr
    sta cptr
    bcc +
    inc ptr+1
    inc cptr+1
+   cpx #0                  ; 256 codes written?
    bne row
!if MODE = 1 {
    lda #$17                ; character set 2: lower and upper case
    sta $d018
}
!if MODE = 2 {
    lda #2                  ; multicolor 1: red
    sta $d022
    lda #5                  ; multicolor 2: green
    sta $d023
    lda $d016
    ora #%00010000          ; multicolor character mode
    sta $d016
}
!if MODE = 3 {
    lda #6                  ; backgrounds 1-3 for screen-code bits 6-7
    sta $d022
    lda #12
    sta $d023
    lda #15
    sta $d024
    lda $d011
    ora #%01000000          ; extended background color mode
    sta $d011
}
hold:
    jmp hold

!if MODE = 2 { FG = 15 } else { FG = 1 }   ; 15 = multicolor cell, local color 7
