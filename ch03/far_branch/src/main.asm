!cpu 6510
!to "build/far.prg", cbm
* = $c000
    cmp #$28
    bcc below           ; 130 bytes away: out of range
    !fill 130, $ea      ; stands for a long block of code
below:
    rts
