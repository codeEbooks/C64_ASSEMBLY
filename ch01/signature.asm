; signature.asm - Chapter 1: a two-register machine signature
; Assemble: acme -f plain -o signature.bin signature.asm
        * = $c000
start:  lda #$07        ; yellow
        sta $d020       ; border
        lda #$00        ; black
        sta $d021       ; background
        rts
