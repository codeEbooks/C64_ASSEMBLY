!to "build/sceneb.prg", cbm
; SCENEB - versioned 256-byte Scene Ferry payload.
* = $2000
    !byte $53,$43,$4e,$31
    !byte 1,2,CHECKSUM,0   ; version, id, XOR of bytes 8-255, reserved
!source "src/sceneb_sum.asm"
    !scr "###############################"
    !scr "# scene b / nebula gate       #"
    !scr "# file id 2  version 1        #"
    !scr "#                             #"
    !scr "#  bbbbb    .  .     bbbbb    #"
    !scr "#  b   b  .      .   b   b    #"
    !scr "#  bbbbb    .  .     bbbbb    #"
    !scr "###############################"
