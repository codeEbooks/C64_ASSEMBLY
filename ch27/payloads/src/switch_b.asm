!to "build/switchb.prg", cbm
; 256-byte payload for Loader Switchboard.
* = $c100
    !text "SCN1"
    !byte 1,2,$b2,0
    !byte $b2
    !fill 247,0
