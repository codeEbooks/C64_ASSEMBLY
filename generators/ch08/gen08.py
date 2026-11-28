"""Chapter 8: dispatch lab (branch ladder vs jump table, VICE = model), the scene manager with a
scripted-input test build, and the first edition's wait_frame that ran every frame twice."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, acme, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import LAB_PRELUDE, STUB, build, labels, run_lab, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch08"
BUILD = ED2 / "build" / "ch08"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}

LAB = '!cpu 6510\n!to "build/lab08.prg", cbm\n' + LAB_PRELUDE + r"""
lab:
; ---- 8.13 branch dispatch: one call for each state 0..3 -------------
ex_branch:
    ldx #0
-   stx state
    jsr dispatch_branch
    ldx state
    inx
    cpx #4
    bne -
; ---- 8.14 table dispatch through an RTS trampoline -----------------
ex_table:
    ldx #0
-   stx state
    jsr dispatch_table
    ldx state
    inx
    cpx #4
    bne -
lab_end:
    rts

dispatch_branch:
    lda state
    beq h_title
    cmp #1
    beq h_play
    cmp #2
    beq h_pause
    jmp h_quit

; push (handler-1) and let RTS jump there: the handler's own RTS
; then returns to whoever called dispatch_table
dispatch_table:
    lda state
    asl
    tax
    lda handlers+1,x
    pha
    lda handlers,x
    pha
    rts

h_title: rts
h_play:  rts
h_pause: rts
h_quit:  rts
lab_code_end:
    rts

handlers: !word h_title-1, h_play-1, h_pause-1, h_quit-1
state:    !byte 0
"""
write_project(REPO / "lab", {"src/main.asm": LAB})
lab, n, L, cpu = run_lab(REPO / "lab", BUILD)
facts["lab_instructions"] = n


def call_costs(section):
    out, recs = [], lab[section]
    for i, r in enumerate(recs):
        if r["text"].startswith("JSR"):
            ret = r["pc"] + 3
            c = 0
            for s in recs[i:]:
                if s["pc"] == ret:
                    break
                c += s["cycles"]
            out.append(c)
    return out


facts["branch_costs"] = call_costs("ex_branch")
facts["table_costs"] = call_costs("ex_table")

# ================================================================ scene manager
RACY = """wait_frame:
-   bit $d011               ; still on line 0 from the last call?
    bmi +
    lda $d012
    beq -
+
-   bit $d011
    bmi -                   ; lines 256-311
    lda $d012
    bne -                   ; lines 1-255
    rts"""
FIXED = """wait_frame:
-   lda $d012               ; still on line 0 from the last call?
    bne +
    bit $d011
    bpl -                   ; low byte 0 and bit 8 clear: line 0
+
-   lda $d012               ; low byte first ...
    bne -
    bit $d011               ; ... then bit 8: 0 means line 0, 1 means 256
    bmi -
    rts"""
MAIN = r"""!cpu 6510
!to "build/scene_manager.prg", cbm

""" + STUB + r"""
SCREEN_ROW  = $05e0         ; row 12
COLOR_ROW   = $d9e0
JOY2        = $dc00
CHROUT      = $ffd2
KERNAL_STOP = $ffe1
handler_ptr = $fb
table_ptr   = $fd
text_ptr    = $fd           ; shares table_ptr: free once the handler runs

STATE_TITLE = 0
STATE_PLAY  = 1
STATE_PAUSE = 2
STATE_QUIT  = 3
STATE_COUNT = 4
NO_STATE    = $ff

start:
    lda #$93
    jsr CHROUT
    lda #STATE_TITLE
    sta current_state
    lda #NO_STATE
    sta pending_state
    lda #0
    sta fire_latch
    sta player_x
    sta frame_no
    jsr scene_call_enter
frame:
    jsr wait_frame
    inc frame_no
    jsr scene_commit        ; transitions happen only here
    lda current_state
    cmp #STATE_QUIT
    beq leave
    jsr scene_call_update
    jsr scene_call_draw
!ifdef TEST {
    lda frame_no
    cmp #SCRIPT_END
    bne frame
} else {
    jsr KERNAL_STOP
    bne frame
}
    lda #STATE_QUIT
    jsr scene_request
    jmp frame
leave:
    rts

; in: A = requested state.  out: C=1 accepted (pending), C=0 rejected
scene_request:
    cmp #STATE_COUNT
    bcs reject
    cmp current_state
    beq reject
    sta pending_state
    sec
    rts
reject:
    clc
    rts

scene_commit:
    lda pending_state
    cmp #NO_STATE
    beq commit_done
    sta next_state
    jsr scene_call_exit     ; old state's exit
    lda next_state
    sta current_state
    lda #NO_STATE
    sta pending_state
    jsr scene_call_enter    ; new state's enter
commit_done:
    rts

scene_call_enter:
    lda #<enter_table
    ldx #>enter_table
    jmp call_state_table
scene_call_update:
    lda #<update_table
    ldx #>update_table
    jmp call_state_table
scene_call_draw:
    lda #<draw_table
    ldx #>draw_table
    jmp call_state_table
scene_call_exit:
    lda #<exit_table
    ldx #>exit_table
    ; falls into call_state_table

; in: A/X = table of four handler addresses
call_state_table:
    sta table_ptr
    stx table_ptr+1
    lda current_state
    asl
    tay
    lda (table_ptr),y
    sta handler_ptr
    iny
    lda (table_ptr),y
    sta handler_ptr+1
    jmp (handler_ptr)       ; tail call: the handler's RTS returns to our caller

title_enter:
    lda #0
    sta player_x
    rts
title_update:
    jsr fire_edge
    bcc +
    lda #STATE_PLAY
    jmp scene_request
+   rts
play_update:
    jsr fire_edge
    bcs pause_now
    inc player_x
    lda player_x
    cmp #40
    bcc +
    lda #0
    sta player_x
+   rts
pause_now:
    lda #STATE_PAUSE
    jmp scene_request
pause_update:
    jsr fire_edge
    bcc +
    lda #STATE_PLAY
    jmp scene_request
+   rts
quit_update:
noop:
    rts

title_draw:
    lda #<title_text
    ldx #>title_text
    ldy #1                  ; white (the first edition used 6: blue on blue)
    jmp draw_message
play_draw:
    lda #<play_text
    ldx #>play_text
    ldy #5
    jsr draw_message
    jsr clear_player_row
    ldx player_x
    lda #0                  ; @
    sta SCREEN_ROW+40,x
    lda #1
    sta COLOR_ROW+40,x
    rts
pause_draw:
    lda #<pause_text
    ldx #>pause_text
    ldy #7
    jmp draw_message
quit_enter:
    lda #$93
    jsr CHROUT
    lda #14
    sta $d020
    lda #6
    sta $d021
    rts

; in: A/X = text address, Y = color
draw_message:
    sta text_ptr
    stx text_ptr+1
    sty draw_color
    ldy #39
-   lda #$20
    sta SCREEN_ROW,y
    lda draw_color
    sta COLOR_ROW,y
    dey
    bpl -
    ldy #0
-   lda (text_ptr),y
    beq +
    sta SCREEN_ROW,y
    iny
    bne -
+   rts

; out: C=1 only on the frame the fire button goes down
fire_edge:
!ifdef TEST {
    ldx frame_no
    lda script,x            ; scripted input, one byte per frame
} else {
    lda JOY2
}
    and #$10                ; bit 4 = 0 while fire is pressed
    beq down
    lda #0
    sta fire_latch
    clc
    rts
down:
    lda fire_latch
    bne held
    inc fire_latch
    sec
    rts
held:
    clc
    rts

clear_player_row:
    ldy #39
-   lda #$20
    sta SCREEN_ROW+40,y
    lda #1
    sta COLOR_ROW+40,y
    dey
    bpl -
    rts

; wait for the start of the next frame: raster line 0, all nine bits
wait_frame:
-   lda $d012               ; still on line 0 from the last call?
    bne +
    bit $d011
    bpl -                   ; low byte 0 and bit 8 clear: line 0
+
-   lda $d012               ; low byte first ...
    bne -
    bit $d011               ; ... then bit 8: 0 means line 0, 1 means 256
    bmi -
    rts

enter_table:  !word title_enter, noop, noop, quit_enter
update_table: !word title_update, play_update, pause_update, quit_update
draw_table:   !word title_draw, play_draw, pause_draw, noop
exit_table:   !word noop, noop, noop, noop

title_text: !scr "title", 0
play_text:  !scr "play", 0
pause_text: !scr "pause", 0

current_state: !byte 0
pending_state: !byte NO_STATE
next_state:    !byte 0
fire_latch:    !byte 0
player_x:      !byte 0
draw_color:    !byte 0
frame_no:      !byte 0
!ifdef TEST {
SCRIPT_END = 200
FIRE = $ef                  ; joystick byte with bit 4 low
IDLE = $ff
script:                     ; frame:  0-29 title, 30 fire -> play,
    !fill 30, IDLE          ;         90 fire -> pause, 140 fire -> play
    !byte FIRE, FIRE, FIRE  ;         (a press lasts three frames)
    !fill 57, IDLE
    !byte FIRE, FIRE, FIRE
    !fill 47, IDLE
    !byte FIRE, FIRE, FIRE
    !fill 60, IDLE
}
"""
write_project(REPO / "scene_manager", {"src/main.asm": MAIN})
rc, msg, prg, vs = build(REPO / "scene_manager")
assert rc == 0, msg
# the scripted test build: same source, TEST defined
tdir = REPO / "scene_manager"
rc, msg = acme("src/main.asm", None, tdir, ("--strict-segments", "-DTEST=1", "-o", "build/scene_test.prg",
                                          "-f", "cbm", "--vicelabels", "build/scene_test.vs"))
assert rc == 0, msg
TL = labels(tdir / "build/scene_test.vs")
# log every committed state change with its frame number
mon = BUILD / "mon_states.txt"
commit_set = TL["commit_done"] - 3          # the JSR scene_call_enter just before commit_done
mon.write_text(f'trace exec {TL["frame"] + 3:04x}\n'
               f'trace exec {commit_set:04x}\ncommand 2 "m {TL["current_state"]:04x} {TL["frame_no"]:04x}"\n',
               encoding="ascii")
run_vice(None, cycles=9_000_000, autostart=tdir / "build/scene_test.prg", moncommands=mon,
         monlog=BUILD / "mon_states.log")
slog = (BUILD / "mon_states.log").read_text(encoding="latin-1").replace(chr(13), "")
frames = [int(x) for x in re.findall(rf"Trace  exec {TL['frame'] + 3:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", slog, re.M)]
changes = []
for m in re.finditer(rf">C:{TL['current_state']:04x}((?:  ?[0-9a-f]{{2}})+)", slog):
    bs = [int(x, 16) for x in m.group(1).split()[:4]]
    changes.append(bs)
# memory order: current_state, pending_state, next_state, fire_latch, player_x, draw_color, frame_no
facts["transitions"] = [{"state": c[0]} for c in changes]
period = [b - a for a, b in zip(frames, frames[1:])]
facts["frame_period"] = sorted(set(period))[:3]
single = [p for p in period[2:] if abs(p - 19656) < 80]
facts["frame_period"] = [min(single), max(single)]
facts["frames_measured"] = len(period[2:])
facts["missed_frames"] = sum(1 for p in period[2:] if abs(p - 39312) < 80)
assert len(single) + facts["missed_frames"] == len(period[2:]), period
# when did each transition happen? read frame_no with a second dump
mon2 = BUILD / "mon_states2.txt"
mon2.write_text(f'trace exec {commit_set:04x}\ncommand 1 "m {TL["frame_no"]:04x} {TL["frame_no"]:04x}"\n',
                encoding="ascii")
run_vice(None, cycles=9_000_000, autostart=tdir / "build/scene_test.prg", moncommands=mon2,
         monlog=BUILD / "mon_states2.log")
s2 = (BUILD / "mon_states2.log").read_text(encoding="latin-1")
fnos = [int(x, 16) for x in re.findall(rf">C:{TL['frame_no']:04x}  ([0-9a-f]{{2}})", s2)]
for t, f in zip(facts["transitions"], fnos):
    t["frame"] = f
names = ["TITLE", "PLAY", "PAUSE", "QUIT"]
facts["transition_text"] = [f"frame {t['frame']}: {names[t['state']]}" for t in facts["transitions"]]
# screenshots in TITLE, PLAY, PAUSE (cycle = the frame stamp + a little)
shots = {"title": 20, "play": 70, "pause": 120}
run_vice(BUILD / "title_ed1.png", cycles=frames[20] + 6000, autostart=REPO / "wait_frame_ed1/build/scene_ed1.prg") if False else None
for k, fr in shots.items():
    run_vice(BUILD / f"{k}.png", cycles=frames[fr] + 6000, autostart=tdir / "build/scene_test.prg")
    to_print(BUILD / f"{k}.png", BUILD / f"fig_{k}.png", scale=2)

RACE = MAIN.replace("scene_manager.prg", "scene_race.prg").replace(FIXED, RACY)
write_project(REPO / "wait_frame_race", {"src/main.asm": RACE})
(REPO / "wait_frame_race/build").mkdir(exist_ok=True)
rc, msg = acme("src/main.asm", None, REPO / "wait_frame_race", ("-DTEST=1", "-o", "build/scene_race.prg", "-f",
                                                                "cbm", "--vicelabels", "build/scene_race.vs"))
assert rc == 0, msg
RL = labels(REPO / "wait_frame_race/build/scene_race.vs")
mon4 = BUILD / "mon_race.txt"
mon4.write_text(f'trace exec {RL["frame"] + 3:04x}\ncommand 1 "r"\n', encoding="ascii")
run_vice(None, cycles=7_000_000, autostart=REPO / "wait_frame_race/build/scene_race.prg", moncommands=mon4,
         monlog=BUILD / "mon_race.log")
rlog = (BUILD / "mon_race.log").read_text(encoding="latin-1")
rl = [int(x) for x in re.findall(r"^\.;[0-9a-f]{4} (?:[0-9a-f]{2} ){6}[01]{8} +(\d+)", rlog, re.M)]
facts["race_lines"] = {"total": len(rl), "after_line_255": sum(1 for x in rl if x > 255)}

# the first edition's wait_frame: line-0 test without bit 8
OLD = MAIN.replace("scene_manager.prg", "scene_ed1.prg").replace(FIXED, r"""wait_frame:                 ; first edition: ignores bit 8 of the raster
-   lda $d012
    beq -
-   lda $d012
    bne -
    rts""")
write_project(REPO / "wait_frame_ed1", {"src/main.asm": OLD})
(REPO / "wait_frame_ed1/build").mkdir(exist_ok=True)
rc, msg = acme("src/main.asm", None, REPO / "wait_frame_ed1", ("-DTEST=1", "-o", "build/scene_ed1.prg", "-f",
                                                               "cbm", "--vicelabels", "build/scene_ed1.vs"))
assert rc == 0, msg
OL = labels(REPO / "wait_frame_ed1/build/scene_ed1.vs")
mon3 = BUILD / "mon_ed1.txt"
mon3.write_text(f'trace exec {OL["frame"] + 3:04x}\n', encoding="ascii")
run_vice(None, cycles=4_000_000, autostart=REPO / "wait_frame_ed1/build/scene_ed1.prg", moncommands=mon3,
         monlog=BUILD / "mon_ed1.log")
olog = (BUILD / "mon_ed1.log").read_text(encoding="latin-1").replace(chr(13), "")
of = [int(x) for x in re.findall(rf"Trace  exec {OL['frame'] + 3:04x}\).*\n\.C:[0-9a-f]{{4}} .* (\d+)$", olog, re.M)]
op = [b - a for a, b in zip(of, of[1:])][2:]
facts["ed1_periods"] = op[:12]
facts["ed1_loops_per_frame"] = round(len(op) / (sum(op) / 19656), 2)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
