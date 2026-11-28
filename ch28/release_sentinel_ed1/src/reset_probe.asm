!cpu 6510
!to "build/reset_probe_ed1.bin", plain
; Generic 8 KiB cartridge image used only as a reset probe.
* = $8000
    !word cold_start
    !word warm_start
    !byte $c3,$c2,$cd,$38,$30  ; "CBM80" with the CBM high bits
cold_start:
warm_start:
    sei
    lda #$2f
    sta $00
    lda #$37
    sta $01
    jsr $fda3                  ; IOINIT
    jsr $fd50                  ; RANTAM
    jsr $fd15                  ; RESTOR
    jsr $ff5b                  ; CINT
    ldx #$fb
    txs
    cli
    jmp ($a000)                ; BASIC cold-start vector
    !fill $2000-(*-$8000),$ff
