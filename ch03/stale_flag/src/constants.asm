; src/constants.asm - register strip
SCREEN_PTR = $fb            ; pointer pair $fb/$fc (free zero page)
COLOR_PTR  = $fd            ; pointer pair $fd/$fe (free zero page)
SCREEN     = $0400 + 12     ; row 0, column 12
COLOR_RAM  = $d800 + 12
BORDER     = $d020
BACKGROUND = $d021
STRIP_LEN  = 16
