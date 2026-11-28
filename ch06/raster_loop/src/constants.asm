; src/constants.asm - raster frame loop
SCREEN          = $0400
COLOR_RAM       = $d800
BORDER          = $d020
VIC_CTRL1       = $d011
VIC_RASTER      = $d012
VIC_IRQ_STATUS  = $d019
VIC_IRQ_ENABLE  = $d01a
IRQ_VECTOR      = $0314
KERNAL_IRQ      = $ea31     ; full KERNAL service: clock, keyboard, then exit
KERNAL_IRQ_EXIT = $ea81     ; restore Y, X, A and RTI
KERNAL_STOP     = $ffe1
PLAYER_ROW      = SCREEN+80
PLAYER_COLOR    = COLOR_RAM+80
RASTER_LINE     = 250
