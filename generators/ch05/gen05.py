"""Chapter 5: stack lab (VICE trace = model), page-one dump, player tick (fixed include), stack leak."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, run_vice  # noqa: E402
from figures import side_by_side, to_print  # noqa: E402
from lablib import LAB_PRELUDE, STUB, build, labels, run_lab, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch05"
BUILD = ED2 / "build" / "ch05"
BUILD.mkdir(parents=True, exist_ok=True)
facts = {}

LAB = '!cpu 6510\n!to "build/lab05.prg", cbm\n' + LAB_PRELUDE + r"""
lab:
    cld
; ---- 5.2-5.4 push, pull and status ---------------------------------
ex_push:
    tsx                     ; X = S
    lda #$a5
    pha                     ; writes $01xx, then S-1
    lda #$00
    php                     ; pushes P (Z=1 here)
    lda #$7f
    plp                     ; P back: Z=1 again although A=$7F
    pla                     ; A=$A5, N=1 from the restored byte
    tsx                     ; back to the starting S
; ---- 5.5 JSR and RTS ----------------------------------------------
ex_call:
    jsr leaf
    nop
; ---- 5.9 value in A, success in C -----------------------------------
ex_carry:
    lda #5
    sta cost
    jsr try_spend_energy    ; energy 12 -> 7, C=1
    lda #9
    sta cost
    jsr try_spend_energy    ; 7 < 9: C=0, energy unchanged
; ---- 5.14 tail call ------------------------------------------------
ex_tail:
    jsr wrapper             ; wrapper JMPs to leaf; leaf's RTS comes back here
    nop
lab_end:
    rts

leaf:
    tsx                     ; S inside a callee: two bytes lower
    rts

wrapper:
    lda #1
    jmp leaf                ; tail call: no second return record

; out: C=1 and A=new energy, or C=0 and A=current energy
try_spend_energy:
    lda energy
    cmp cost
    bcc spend_failed
    sbc cost                ; CMP left C=1: no borrow
    sta energy
    sec
    rts
spend_failed:
    clc
    rts

lab_code_end:
    rts
energy: !byte 12
cost:   !byte 0
"""
write_project(REPO / "lab", {"src/main.asm": LAB})
lab, n, L, cpu = run_lab(REPO / "lab", BUILD)
facts["lab_instructions"] = n
facts["energy_after"] = cpu.m[L["energy"]]
# a real look at page one inside the callee
mon = BUILD / "mon_page1.txt"
mon.write_text(f'trace exec {L["leaf"]:04x}\ncommand 1 "m 01f0 01ff"\n', encoding="ascii")
run_vice(None, cycles=12_000_000, autostart=REPO / "lab/build/lab05.prg", moncommands=mon,
         monlog=BUILD / "mon_page1.log")
plog = (BUILD / "mon_page1.log").read_text(encoding="latin-1").replace("\r", "")
first = plog.index("Trace  exec")
dump = re.findall(r"^>C:01f[0-9a-f]((?:  ?[0-9a-f]{2})+)", plog[first:], re.M)[:4]
page1 = [int(x, 16) for chunk in dump for x in chunk.split()[:4]]
hdr = re.search(r"\.C:[0-9a-f]{4} .*SP:([0-9a-f]{2})", plog[first:])
sp_in_leaf = int(hdr.group(1), 16)
ret_lo, ret_hi = page1[(sp_in_leaf + 1) - 0xF0], page1[(sp_in_leaf + 2) - 0xF0]
jsr_at = next(m["pc"] for m in lab["ex_call"] if m["text"].startswith("JSR"))
facts["page1"] = {"sp_in_leaf": sp_in_leaf, "ret": (ret_hi << 8) | ret_lo, "jsr_at": jsr_at,
                  "bytes": " ".join(f"{b:02X}" for b in page1)}
assert facts["page1"]["ret"] == jsr_at + 2           # address of the JSR's last byte

# ================================================================ player tick
CONST = """\
; src/constants.asm - player tick
SCREEN    = $0400
COLOR_RAM = $d800
WHITE     = $01
YELLOW    = $07
MAX_X     = 39
"""
MAIN = """\
!cpu 6510
!to "build/player_tick.prg", cbm
!source "src/constants.asm"     ; the line the first edition forgot

""" + STUB + """
; call tree: start -> init_screen, draw_label, tick_player
;            tick_player -> update_player, render_player, render_status
;            render_status -> draw_hex_byte
start:
    cld
    tsx
    stx entry_sp            ; S as BASIC's SYS left it
    lda #10
    sta player_x
    lda #3
    sta delta_x
    jsr init_screen
    jsr draw_label
    jsr tick_player
    tsx
    cpx entry_sp            ; balanced?
    bne stack_fault
    rts

stack_fault:
    lda #2
    sta $d020               ; red border: stop and inspect
    jmp stack_fault

tick_player:
    jsr update_player
    jsr render_player
    jsr render_status
    rts

; in: player_x, delta_x (0..255).  out: player_x, saturated at MAX_X
; mod: A, N, Z, C.  stack: 0 bytes beyond the return record
update_player:
    lda player_x
    clc
    adc delta_x
    cmp #MAX_X+1
    bcc store_player_x
    lda #MAX_X
store_player_x:
    sta player_x
    rts

render_player:
    ldx player_x
    lda #$00                ; screen code of @
    sta SCREEN+80,x         ; row 2
    lda #YELLOW
    sta COLOR_RAM+80,x
    rts

draw_label:
    ldx #0
label_loop:
    lda label_text,x
    beq label_done
    sta SCREEN,x
    lda #WHITE
    sta COLOR_RAM,x
    inx
    bne label_loop
label_done:
    rts

render_status:
    ldx #9
    lda player_x
    jmp draw_hex_byte       ; tail call (Section 5.14)

; in: A=byte, X=column.  out: X+2.  mod: A, Y, N, Z.  stack: +1
draw_hex_byte:
    pha
    lsr
    lsr
    lsr
    lsr
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    pla
    and #$0f
    tay
    lda hex_chars,y
    sta SCREEN,x
    inx
    rts

init_screen:
    ldx #119                ; clear rows 0-2
clear_loop:
    lda #$20
    sta SCREEN,x
    lda #WHITE
    sta COLOR_RAM,x
    dex
    bpl clear_loop
    rts

label_text: !scr "player x:", 0
hex_chars:  !scr "0123456789abcdef"
player_x:   !byte 0
delta_x:    !byte 0
entry_sp:   !byte 0
"""
write_project(REPO / "player_tick", {"src/constants.asm": CONST, "src/main.asm": MAIN})
rc, msg, prg, vs = build(REPO / "player_tick")
assert rc == 0, msg
PL = labels(vs)
mon2 = BUILD / "mon_tick.txt"
mon2.write_text(f'trace exec {PL["start"]:04x}\ncommand 1 "r"\n'
                f'trace exec {PL["stack_fault"] - 1:04x}\ncommand 2 "m 0400 0409"\n', encoding="ascii")
run_vice(BUILD / "tick.png", cycles=8_000_000, autostart=prg, moncommands=mon2, monlog=BUILD / "mon_tick.log")
tlog = (BUILD / "mon_tick.log").read_text(encoding="latin-1").replace("\r", "")
sps = re.findall(r"Trace  exec [0-9a-f]{4}.*\n\.C:[0-9a-f]{4} .*SP:([0-9a-fA-F]{2})", tlog)
facts["tick_sp_entry_exit"] = sps[:2]
assert len(sps) >= 2 and sps[0] == sps[1], sps
facts["tick_size"] = prg.stat().st_size

# ================================================================ stack leak
LEAK = MAIN.replace("player_tick.prg", "leak.prg").replace(
    """render_status:
    ldx #9
    lda player_x
    jmp draw_hex_byte       ; tail call (Section 5.14)
""", """render_status:
    pha                     ; save A ...
    lda player_x
    cmp #MAX_X
    beq status_done         ; BUG: this exit forgets the PLA
    ldx #9
    jsr draw_hex_byte
    pla
status_done:
    rts
""").replace("    lda #3\n    sta delta_x", "    lda #40\n    sta delta_x       ; reaches MAX_X: the leaking path")
write_project(REPO / "stack_leak", {"src/constants.asm": CONST, "src/main.asm": LEAK})
rc, msg, lprg, _ = build(REPO / "stack_leak")
assert rc == 0, msg
run_vice(BUILD / "leak.png", cycles=8_000_000, autostart=lprg)
LL = labels(REPO / "stack_leak/build/leak.vs")
mon3 = BUILD / "mon_leak.txt"
mon3.write_text(f'trace exec {LL["status_done"]:04x}\ncommand 1 "m 01f0 01ff"\n', encoding="ascii")
run_vice(None, cycles=8_000_000, autostart=lprg, moncommands=mon3, monlog=BUILD / "mon_leak.log")
llog = (BUILD / "mon_leak.log").read_text(encoding="latin-1").replace("\r", "")
f0 = llog.index("Trace  exec")
hdr = re.search(r"\.C:[0-9a-f]{4} .*SP:([0-9a-fA-F]{2})", llog[f0:])
sp = int(hdr.group(1), 16)
dump = re.findall(r"^>C:01f[0-9a-f]((?:  ?[0-9a-f]{2})+)", llog[f0:], re.M)[:4]
pg = [int(x, 16) for chunk in dump for x in chunk.split()[:4]]
ret = pg[sp + 1 - 0xF0] | (pg[sp + 2 - 0xF0] << 8)
facts["leak"] = {"sp_at_rts": sp, "pulled": f"${ret:04X}", "goes_to": f"${(ret + 1) & 0xFFFF:04X}",
                 "tick_player_return": f"${LL['tick_player'] + 5:04X}", "saved_a": f"${pg[sp + 1 - 0xF0]:02X}"}
side_by_side([BUILD / "tick.png", BUILD / "leak.png"], BUILD / "fig_pair.png", scale=2, crop=None)
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
