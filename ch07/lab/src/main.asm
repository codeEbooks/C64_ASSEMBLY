!cpu 6510
!to "build/lab07.prg", cbm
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
    sei
    lda $d011
    sta saved_d011
    and #%11101111          ; DEN=0: screen blanked, no badlines
    sta $d011
    ldx #2                  ; two complete frames with DEN=0
frame:
-   bit $d011
    bpl -
-   bit $d011
    bmi -
    dex
    bne frame
    jsr lab
    lda saved_d011
    sta $d011
    cli
    rts
saved_d011: !byte 0

ptr        = $fb            ; a zero-page pointer pair
ENT_X      = 0              ; record layout, 6 bytes
ENT_Y      = 1
ENT_DX     = 2
ENT_DY     = 3
ENT_GLYPH  = 4
ENT_FLAGS  = 5
ENTITY_SIZE = 6

lab:
    cld
; ---- 7.2 build a pointer, 7.5 advance it by one across a page ------
ex_ptr:
    lda #<message
    sta ptr
    lda #>message
    sta ptr+1
    lda #$ff                ; now pretend it points at $12FF
    sta ptr
    lda #$12
    sta ptr+1
    inc ptr                 ; $FF -> $00, Z=1
    bne +
    inc ptr+1               ; $12 -> $13: $1300, not $1200
+
; ---- 7.5 advance by a stride of 6 --------------------------------
ex_stride:
    lda #$fe
    sta ptr
    lda #$20
    sta ptr+1               ; $20FE
    clc
    lda ptr
    adc #ENTITY_SIZE
    sta ptr                 ; $04, C=1
    lda ptr+1
    adc #0                  ; carry into the high byte: $2104
    sta ptr+1
; ---- 7.7 a table replaces a branch ladder -----------------------
ex_table:
    ldx #3                  ; direction 3 = left
    lda dx_table,x
    sta player_dx           ; $FF = -1
    lda dy_table,x
    sta player_dy
; ---- 7.8 structure of arrays: move every active entity ----------
ex_soa:
    ldx #3
-   lda soa_flags,x
    beq +                   ; inactive: skip
    lda soa_x,x
    clc
    adc soa_dx,x
    sta soa_x,x
+   dex
    bpl -
; ---- 7.10 index times eight, 7.11 an offset table ----------------
ex_index:
    ldx #5
    txa
    asl
    asl
    asl                     ; 5 * 8 = 40
    tay
    ldx #5
    ldy entity_offset,x     ; 5 * 6 = 30, from the table
; ---- 7.13 one pointer selects one record ------------------------
ex_record:
    lda #<records+ENTITY_SIZE
    sta ptr
    lda #>records+ENTITY_SIZE
    sta ptr+1               ; second record
    ldy #ENT_X
    lda (ptr),y
    ldy #ENT_GLYPH
    lda (ptr),y
    ldy #ENT_FLAGS
    lda (ptr),y
; ---- 7.21 a pointer pair that starts at $FF -----------------------
ex_wrap:
    lda #$2f
    sta $00                 ; the value the KERNAL already put there
    lda #$11
    sta $c240               ; the byte we mean to read
    lda #$99
    sta $2f40               ; the byte we will actually read
    lda #$40
    sta $ff                 ; pointer low byte at $FF ...
    lda #$c2
    sta $0100               ; ... high byte meant to be at $0100
    ldy #0
    lda ($ff),y             ; reads the high byte from $00, not $0100
lab_end:
    rts

message:       !scr "ready"
dx_table:      !byte 0, 1, 0, $ff, 0
dy_table:      !byte 0, 0, 1, 0, $ff
player_dx:     !byte 0
player_dy:     !byte 0
soa_x:         !byte 10, 20, 30, 40
soa_dx:        !byte 1, $ff, 2, 3
soa_flags:     !byte 1, 1, 0, 1
entity_offset: !byte 0, 6, 12, 18, 24, 30, 36, 42
records:       !byte 10, 12, 1, 0, $51, 1   ; x y dx dy glyph flags
               !byte 30, 12, $ff, 0, $57, 1
