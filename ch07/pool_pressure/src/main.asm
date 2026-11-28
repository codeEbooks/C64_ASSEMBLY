!cpu 6510
!to "build/pressure.prg", cbm

* = $0801
    !word basic_end
    !word 10
    !byte $9e, $20
    !text "2064"
    !byte 0
basic_end:
    !word 0
    !fill $0810-*, 0

SCREEN_ROW   = $05e0        ; row 12
COLOR_ROW    = $d9e0
CHROUT       = $ffd2
STOP         = $ffe1
entity_ptr   = $fb

ENT_X        = 0            ; record layout
ENT_OLD_X    = 1
ENT_DX       = 2
ENT_GLYPH    = 3
ENT_COLOR    = 4
ENT_FLAGS    = 5
ENTITY_SIZE  = 6
MAX_ENTITIES = 8
FLAG_ACTIVE  = 1
FRAMES       = 160

start:
    lda #$93
    jsr CHROUT              ; clear the screen
    jsr reset_pool
    lda #4                  ; x
    ldx #1                  ; dx
    ldy #$51                ; glyph: ball
    jsr set_spawn_params
    lda #1                  ; white
    sta spawn_color
    jsr spawn_entity
    lda #14
    ldx #2
    ldy #$57                ; glyph: circle
    jsr set_spawn_params
    lda #7                  ; yellow
    sta spawn_color
    jsr spawn_entity
    lda #25
    ldx #3
    ldy #$58                ; glyph: club
    jsr set_spawn_params
    lda #13                 ; light green
    sta spawn_color
    jsr spawn_entity

    ldx #6                  ; six more spawns: nine in total
more:
    txa
    pha
    lda #0
    ldx #1
    ldy #$2a
    jsr set_spawn_params
    jsr spawn_entity
    rol results             ; collect C, one bit per spawn
    pla
    tax
    dex
    bne more
    lda #FRAMES
    sta ticks_left
frame:
    jsr wait_frame
    jsr update_and_draw
    jsr STOP
    beq done
    dec ticks_left
    bne frame
done:
    rts

set_spawn_params:
    sta spawn_x
    stx spawn_dx
    sty spawn_glyph
    rts

point_first:
    lda #<entities
    sta entity_ptr
    lda #>entities
    sta entity_ptr+1
    rts

reset_pool:
    jsr point_first
    lda #0
    ldy #MAX_ENTITIES*ENTITY_SIZE-1
clear:
    sta (entity_ptr),y
    dey
    bpl clear
    rts

; out: C=1 and the record filled, or C=0 when every slot is active
spawn_entity:
    jsr point_first
    lda #MAX_ENTITIES
    sta entity_left
find:
    ldy #ENT_FLAGS
    lda (entity_ptr),y
    and #FLAG_ACTIVE
    beq store
    jsr next_entity
    dec entity_left
    bne find
    clc                     ; no free record
    rts
store:
    ldy #ENT_X
    lda spawn_x
    sta (entity_ptr),y
    iny
    sta (entity_ptr),y      ; old X starts equal
    iny
    lda spawn_dx
    sta (entity_ptr),y
    iny
    lda spawn_glyph
    sta (entity_ptr),y
    iny
    lda spawn_color
    sta (entity_ptr),y
    iny
    lda #FLAG_ACTIVE
    sta (entity_ptr),y      ; publish last
    sec
    rts

update_and_draw:
    lda #32
    ldy #39
clear_row:
    sta SCREEN_ROW,y
    dey
    bpl clear_row
    jsr point_first
    lda #MAX_ENTITIES
    sta entity_left
entity:
    ldy #ENT_FLAGS
    lda (entity_ptr),y
    and #FLAG_ACTIVE
    beq advance
    ldy #ENT_X
    lda (entity_ptr),y      ; A = current X
    ldy #ENT_OLD_X
    sta (entity_ptr),y      ; keep it as old X
    ldy #ENT_DX
    clc
    adc (entity_ptr),y      ; A = X + DX
    cmp #40
    bcc store_x
    sbc #40                 ; wrap around the row
store_x:
    ldy #ENT_X
    sta (entity_ptr),y
    sta draw_x
    ldy #ENT_GLYPH
    lda (entity_ptr),y
    ldy draw_x
    sta SCREEN_ROW,y
    ldy #ENT_COLOR
    lda (entity_ptr),y
    ldy draw_x
    sta COLOR_ROW,y
advance:
    jsr next_entity
    dec entity_left
    bne entity
    rts

next_entity:
    clc
    lda entity_ptr
    adc #ENTITY_SIZE
    sta entity_ptr
    lda entity_ptr+1
    adc #0
    sta entity_ptr+1
    rts

wait_frame:                 ; wait for raster line 0, then leave it
-   lda $d011
    bmi -
    lda $d012
    bne -
-   lda $d012
    beq -
    rts

spawn_x:     !byte 0
spawn_dx:    !byte 0
spawn_glyph: !byte 0
spawn_color: !byte 0
entity_left: !byte 0
ticks_left:  !byte 0
draw_x:      !byte 0
results:     !byte 0
entities:
    !fill MAX_ENTITIES*ENTITY_SIZE, 0
