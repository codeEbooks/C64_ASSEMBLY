!cpu 6510
!to "build/far_fixed.prg", cbm
* = $c000
    cmp #$28
    bcs not_below       ; inverted condition jumps over the JMP
    jmp below
not_below:
    !fill 130, $ea
below:
    rts
