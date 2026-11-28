"""Chapter 6: raster frame loop (fixed include), interrupt latency and frame period measured in VICE,
the CPU budget of a frame with the screen on and off, and an interrupt that is never acknowledged."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import STUB, build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch06"
BUILD = ED2 / "build" / "ch06"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}

CONST = """\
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
"""
MAIN = """\
!cpu 6510
!to "build/raster_loop.prg", cbm
!source "src/constants.asm"     ; missing in the first edition

""" + STUB + """
start:
    cld
    lda #10
    sta player_x
    sta old_x
    lda #0
    sta frame_ready
    sta frame_tick
    sta frame_div
    jsr draw_player
    jsr install_irq

main_loop:
    jsr take_frame          ; C=1: a frame token was waiting
    bcc poll_stop
    inc frame_div
    lda frame_div
    and #$03                ; move once every four frames
    bne poll_stop
    jsr step_player
    jsr draw_player
poll_stop:
    jsr KERNAL_STOP         ; Z=1 when RUN/STOP is down
    bne main_loop
    jsr remove_irq
    rts

install_irq:
    sei                     ; nothing may interrupt a half-written vector
    lda IRQ_VECTOR
    sta old_irq
    lda IRQ_VECTOR+1
    sta old_irq+1
    lda #<raster_irq
    sta IRQ_VECTOR
    lda #>raster_irq
    sta IRQ_VECTOR+1
    lda #RASTER_LINE
    sta VIC_RASTER
    lda VIC_CTRL1
    and #$7f                ; compare bit 8 = 0, keep the display bits
    sta VIC_CTRL1
    lda #$01
    sta VIC_IRQ_STATUS      ; clear a stale raster latch
    lda VIC_IRQ_ENABLE
    ora #$01
    sta VIC_IRQ_ENABLE      ; then allow raster interrupts
    cli
    rts

remove_irq:
    sei
    lda VIC_IRQ_ENABLE
    and #$fe
    sta VIC_IRQ_ENABLE
    lda #$01
    sta VIC_IRQ_STATUS
    lda old_irq
    sta IRQ_VECTOR
    lda old_irq+1
    sta IRQ_VECTOR+1
    cli
    rts

; entered from the KERNAL with A, X, Y already saved
raster_irq:
    lda VIC_IRQ_STATUS
    and #$01
    beq chain_kernal        ; not ours: the CIA timer
raster_hit:
    lda #$01
    sta VIC_IRQ_STATUS      ; acknowledge
    inc BORDER              ; a visible bracket around the work
    inc frame_tick
    lda #$01
    sta frame_ready
    dec BORDER
    jmp KERNAL_IRQ_EXIT
chain_kernal:
    jmp KERNAL_IRQ

; out: C=1 if a frame token was taken
take_frame:
    sei                     ; read and clear as one transaction
    lda frame_ready
    beq no_frame
    lda #0
    sta frame_ready
    cli
    sec
    rts
no_frame:
    cli
    clc
    rts

step_player:
    inc player_x
    lda player_x
    cmp #40
    bcc step_done
    lda #0
    sta player_x
step_done:
    rts

draw_player:
    ldx old_x
    lda #$20                ; erase the old cell
    sta PLAYER_ROW,x
    ldx player_x
    lda #$00                ; screen code of @
    sta PLAYER_ROW,x
    lda #$07
    sta PLAYER_COLOR,x
    stx old_x
    rts

old_irq:     !word 0
frame_ready: !byte 0
frame_tick:  !byte 0
frame_div:   !byte 0
player_x:    !byte 0
old_x:       !byte 0
"""
write_project(REPO / "raster_loop", {"src/constants.asm": CONST, "src/main.asm": MAIN})
rc, msg, prg, vs = build(REPO / "raster_loop")
assert rc == 0, msg
L = labels(vs)

# latency and period: trace the handler's first instruction for many frames
mon = BUILD / "mon_irq.txt"
mon.write_text(f'trace exec {L["raster_hit"]:04x}\ncommand 1 "r"\n', encoding="ascii")
run_vice(BUILD / "loop.png", cycles=6_000_000, autostart=prg, moncommands=mon, monlog=BUILD / "mon_irq.log")
log = (BUILD / "mon_irq.log").read_text(encoding="latin-1").replace("\r", "")
regs = re.findall(r"^\.;([0-9a-f]{4}) [0-9a-f]{2} [0-9a-f]{2} [0-9a-f]{2} [0-9a-f]{2} [0-9a-f]{2} [0-9a-f]{2} "
                  r"[01]{8} +(\d+) +(\d+) +(\d+)", log, re.M)
hits = [(int(lin), int(cyc) - 8, int(sw) - 8) for pc, lin, cyc, sw in regs]   # back to the handler entry (8 cycles)
facts["irq_hits"] = len(hits)
hits = hits[1:]                          # the first entry may predate a settled loop
on_line = [h for h in hits if h[0] == 250]
facts["irq_lines"] = {str(l): sum(1 for h in hits if h[0] == l) for l in sorted(set(h[0] for h in hits))}
cycs = [h[1] for h in on_line]
facts["entry_cycle"] = {"min": min(cycs), "max": max(cycs), "n": len(cycs)}
late = [h for h in hits if h[0] != 250]
facts["late_entries"] = [(h[0], h[1]) for h in late][:5]
periods = [b[2] - a[2] for a, b in zip(hits, hits[1:])]
frames = sum(round(p / 19656) for p in periods)
facts["period_mean"] = (hits[-1][2] - hits[0][2]) / frames
facts["period_min_max"] = (min(periods), max(periods))
assert abs(facts["period_mean"] - 19656) < 2, facts["period_mean"]
facts["model_entry_min"] = 7 + 29       # interrupt sequence + KERNAL $FF48 up to JMP ($0314)

# a frame on screen while the loop is running (stripe at line 250, @ moving)
to_print(BUILD / "loop.png", BUILD / "fig_loop.png", scale=3, crop=None)

# no acknowledgement: the request stays active and the handler runs again at once
write_project(REPO / "no_ack", {"src/constants.asm": CONST, "src/main.asm": MAIN.replace(
    "raster_loop.prg", "no_ack.prg").replace(
    "    lda #$01\n    sta VIC_IRQ_STATUS      ; acknowledge\n", "                            ; BUG: no acknowledgement\n")})
rc, msg, nprg, nvs = build(REPO / "no_ack")
assert rc == 0, msg
NL = labels(nvs)
run_vice(BUILD / "noack.png", cycles=6_000_000, autostart=nprg)
mon2 = BUILD / "mon_noack.txt"
mon2.write_text(f'trace exec {NL["step_player"]:04x}\ncommand 1 "r"\ntrace exec {NL["raster_irq"]:04x}\n',
                encoding="ascii")
run_vice(None, cycles=4_000_000, autostart=nprg, moncommands=mon2, monlog=BUILD / "mon_noack.log")
nlog = (BUILD / "mon_noack.log").read_text(encoding="latin-1")
facts["noack"] = {"handler_entries": nlog.count(f"Trace  exec {NL['raster_irq']:04x}"),
                  "player_steps": nlog.count(f"Trace  exec {NL['step_player']:04x}")}
mon3 = BUILD / "mon_ok.txt"
mon3.write_text(f'trace exec {L["step_player"]:04x}\ncommand 1 "r"\ntrace exec {L["raster_irq"]:04x}\n',
                encoding="ascii")
run_vice(None, cycles=4_000_000, autostart=prg, moncommands=mon3, monlog=BUILD / "mon_ok.log")
olog = (BUILD / "mon_ok.log").read_text(encoding="latin-1")
facts["ok"] = {"handler_entries": olog.count(f"Trace  exec {L['raster_irq']:04x}"),
               "player_steps": olog.count(f"Trace  exec {L['step_player']:04x}")}
side_by_side([BUILD / "loop.png", BUILD / "noack.png"], BUILD / "fig_pair.png", scale=2, crop=None)

# ===================================================== the CPU budget of a frame
BUDGET = """\
!cpu 6510
!to "build/budget.prg", cbm
""" + STUB + """
; Count how many 16-cycle loop passes fit between two raster interrupts,
; with the screen on (badlines) and off.  Only the raster IRQ is enabled.
FRAMES = 4

start:
    sei
    lda #$7f
    sta $dc0d               ; CIA 1: no timer interrupts during the test
    lda $dc0d               ; acknowledge anything pending
    lda #<irq
    sta $0314
    lda #>irq
    sta $0315
    lda #250
    sta $d012
    lda $d011
    and #$7f
    sta $d011
    lda #1
    sta $d019
    sta $d01a
    cli

    ldx #0                  ; pass 0: screen on
    jsr measure
    lda $d011
    and #%11101111          ; DEN=0
    sta $d011
    jsr wait_token          ; one whole frame with DEN=0 before measuring
    jsr wait_token
    ldx #1                  ; pass 1: screen off
    jsr measure
    lda $d011
    ora #%00010000
    sta $d011

    sei                     ; give the machine back
    lda #0
    sta $d01a
    lda #1
    sta $d019
    lda #$31
    sta $0314
    lda #$ea
    sta $0315
    lda #$81
    sta $dc0d               ; CIA 1 timer interrupt on again
    cli
    rts

; X = slot.  Counts loop passes over FRAMES frames into count_lo/hi,X
measure:
    jsr wait_token          ; start exactly at a token
    lda #0
    sta count_lo,x
    sta count_hi,x
    lda #FRAMES
    sta frames_left
count:
    inc count_lo,x          ; 7
    bne +                   ; 3 (2 + INC hi 7 = 9 on a wrap)
    inc count_hi,x
+   lda token               ; 4
    beq count               ; 3   -> 17 cycles per pass, 23 on a wrap
    lda #0
    sta token
    dec frames_left
    bne count
    rts

wait_token:
    lda #0
    sta token
-   lda token
    beq -
    rts

irq:
    lda #1
    sta $d019
    sta token
    jmp $ea81

token:       !byte 0
frames_left: !byte 0
count_lo:    !byte 0, 0
count_hi:    !byte 0, 0
done:        !byte 0
"""
write_project(REPO / "frame_budget", {"src/main.asm": BUDGET})
rc, msg, bprg, bvs = build(REPO / "frame_budget")
assert rc == 0, msg
BL = labels(bvs)
# trace every pass of the counting loop: the gap between two passes is the pass's real duration
mon4 = BUILD / "mon_budget.txt"
mon4.write_text(f'trace exec {BL["count"]:04x}\n', encoding="ascii")
run_vice(None, cycles=3_400_000, autostart=bprg, moncommands=mon4, monlog=BUILD / "mon_budget.log")
blog = (BUILD / "mon_budget.log").read_text(encoding="latin-1").replace(chr(13), "")
stamps = [int(x) for x in re.findall(r"^\.C:[0-9a-f]{4} .* (\d+)$", blog, re.M)]
gaps = [b - a for a, b in zip(stamps, stamps[1:])]
gaps = gaps[1:] if gaps and gaps[0] > 100000 else gaps
split = max(range(len(gaps)), key=lambda k: gaps[k])          # the two-frame pause between the passes
from collections import Counter
on, off = Counter(gaps[:split]), Counter(gaps[split + 1:])
def group(c):
    g = {"normal (17)": 0, "high byte (23)": 0, "badline (55-62)": 0, "interrupt (70+)": 0}
    for d, n in c.items():
        if d == 17: g["normal (17)"] += n
        elif d == 23: g["high byte (23)"] += n
        elif 55 <= d <= 62: g["badline (55-62)"] += n
        elif d >= 70: g["interrupt (70+)"] += n
    return g
facts["budget"] = {"on": group(on), "off": group(off),
                   "badline_gaps": sorted(d for d in on if 55 <= d <= 62),
                   "irq_gaps": sorted(d for d in on if 70 <= d < 400)}
facts["badline_stolen"] = [d - 17 for d in facts["budget"]["badline_gaps"]]
assert facts["budget"]["off"]["badline (55-62)"] == 0, facts["budget"]
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
