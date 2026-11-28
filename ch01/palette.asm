; palette.asm - Chapter 1: the sixteen colors, each with its number
; Assemble: acme palette.asm   (writes palette.prg, load and RUN)
; Screen text is written in lower case: ACME's !scr keeps the case you type,
; and upper-case letters become graphics characters (see Where it breaks).
!to "palette.prg", cbm
        * = $0801
        !word basic_end, 10     ; BASIC line 10: SYS 2061
        !byte $9e
        !text "2061"
        !byte 0
basic_end:
        !word 0

SCREEN_PTR = $fb                ; two zero-page pointers, free while
COLOR_PTR  = $fd                ; the program owns the machine
NAME_PTR   = $f7
NAME_LEN   = 15
BAR_FIRST  = 16                 ; bar occupies columns COL0+16..COL0+31
BAR_LAST   = 31

start:  lda #0
        sta $d020               ; black border
        sta $d021               ; black background
        jsr $e544               ; KERNAL: clear the screen
        ldx #0
entry:  stx index
        lda row_lo,x
        sta SCREEN_PTR
        lda row_hi,x
        sta SCREEN_PTR+1
        lda col_lo,x
        sta COLOR_PTR
        lda col_hi,x
        sta COLOR_PTR+1
        lda name_lo,x
        sta NAME_PTR
        lda name_hi,x
        sta NAME_PTR+1
        ldy #NAME_LEN-1
name:   lda (NAME_PTR),y        ; label text, white
        sta (SCREEN_PTR),y
        lda #1
        sta (COLOR_PTR),y
        dey
        bpl name
        ldy #BAR_LAST
bar:    lda #$a0                ; reverse-video space: a solid cell
        sta (SCREEN_PTR),y
        lda index               ; color number = entry number
        sta (COLOR_PTR),y
        dey
        cpy #BAR_FIRST
        bcs bar
        ldx index
        inx
        cpx #16
        bne entry
hold:   jmp hold                ; keep the picture on screen

index:  !byte 0
row_lo: !byte $a4,$cc,$f4,$1c,$44,$6c,$94,$bc,$e4,$0c,$34,$5c,$84,$ac,$d4,$fc
row_hi: !byte $04,$04,$04,$05,$05,$05,$05,$05,$05,$06,$06,$06,$06,$06,$06,$06
col_lo: !byte $a4,$cc,$f4,$1c,$44,$6c,$94,$bc,$e4,$0c,$34,$5c,$84,$ac,$d4,$fc
col_hi: !byte $d8,$d8,$d8,$d9,$d9,$d9,$d9,$d9,$d9,$da,$da,$da,$da,$da,$da,$da
name_lo: !byte <(names+15*0),<(names+15*1),<(names+15*2),<(names+15*3),<(names+15*4),<(names+15*5),<(names+15*6),<(names+15*7),<(names+15*8),<(names+15*9),<(names+15*10),<(names+15*11),<(names+15*12),<(names+15*13),<(names+15*14),<(names+15*15)
name_hi: !byte >(names+15*0),>(names+15*1),>(names+15*2),>(names+15*3),>(names+15*4),>(names+15*5),>(names+15*6),>(names+15*7),>(names+15*8),>(names+15*9),>(names+15*10),>(names+15*11),>(names+15*12),>(names+15*13),>(names+15*14),>(names+15*15)
names:
        !scr " 0 black       "
        !scr " 1 white       "
        !scr " 2 red         "
        !scr " 3 cyan        "
        !scr " 4 purple      "
        !scr " 5 green       "
        !scr " 6 blue        "
        !scr " 7 yellow      "
        !scr " 8 orange      "
        !scr " 9 brown       "
        !scr "10 light red   "
        !scr "11 dark grey   "
        !scr "12 grey        "
        !scr "13 light green "
        !scr "14 light blue  "
        !scr "15 light grey  "
