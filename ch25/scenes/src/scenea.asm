!to "build/scenea.prg", cbm
; SCENEA - versioned 256-byte Scene Ferry payload.
* = $2000
    !byte $53,$43,$4e,$31
    !byte 1,1,CHECKSUM,0   ; version, id, XOR of bytes 8-255, reserved
!source "src/scenea_sum.asm"
    !scr "*******************************"
    !scr "* scene a / asteroid relay    *"
    !scr "* file id 1  version 1        *"
    !scr "*                             *"
    !scr "*  aaaaa      +       aaaaa   *"
    !scr "*  a   a   +     +   a   a    *"
    !scr "*  aaaaa      +      aaaaa    *"
    !scr "*******************************"
