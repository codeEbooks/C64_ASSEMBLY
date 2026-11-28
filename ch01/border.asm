; border.asm - Chapter 1: six bytes that change the border
; Assemble: acme -f plain -o border.bin border.asm
        * = $c000
start:  lda #$02        ; load the immediate value 2 into A
        sta $d020       ; store A in the border-color register
        rts             ; return to the caller
