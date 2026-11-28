!to "build/switcha.prg", cbm
; 256-byte payload for Loader Switchboard.
* = $c100
    !text "SCN1"
    !byte 1,1,$a1,0
    !byte $a1
    !fill 247,0
