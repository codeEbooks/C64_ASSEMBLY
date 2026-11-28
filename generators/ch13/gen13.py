"""Chapter 13: SID Command Deck. A test build plays the five sound events from a script; VICE records
the audio; the generator measures the pitch of each event against the SID formula and draws a
spectrogram. A tone lab checks frequency = register x clock / 2^24 for three notes."""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from audio import load, pitch, spectrogram, envelope  # noqa: E402
from c64env import ED2, ROOT, acme, record_audio, run_vice  # noqa: E402
from figures import to_print  # noqa: E402
from lablib import STUB, build, labels, write_project  # noqa: E402

REPO = ED2 / "repo" / "ch13"
BUILD = ED2 / "build" / "ch13"
BUILD.mkdir(parents=True, exist_ok=True)
PAL = 985248
facts = {}
ed1 = (ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch13_sid_command_deck/sid_command_deck.asm").read_text(encoding="utf-8")


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


# ---- tone lab: three register values, one second each ----------------------------
TONES = [7493, 0x1800, 0x3000]          # 440 Hz on PAL, and two of the deck's presets
TONE = """!cpu 6510
!to "build/tones.prg", cbm
""" + STUB + """
; three triangle tones, one second (50 frames) each, on voice 1
start:
    sei
    lda #15
    sta $d418               ; volume 15, no filter
    lda #$00
    sta $d405               ; attack 0, decay 0
    lda #$f0
    sta $d406               ; sustain 15, release 0
    ldx #0
next:
    lda freq_lo,x
    sta $d400
    lda freq_hi,x
    sta $d401
    lda #$11                ; triangle + gate
    sta $d404
    ldy #50
frame:
-   bit $d011               ; wait for one frame: line 256+ ...
    bpl -
-   bit $d011               ; ... then line 0
    bmi -
    dey
    bne frame
    inx
    cpx #3
    bne next
    lda #$10                ; gate off
    sta $d404
    cli
    rts
freq_lo: !byte """ + ",".join(f"${t & 0xFF:02x}" for t in TONES) + """
freq_hi: !byte """ + ",".join(f"${t >> 8:02x}" for t in TONES) + "\n"
write_project(REPO / "tones", {"src/main.asm": TONE})
rc, msg, tprg, _ = build(REPO / "tones")
assert rc == 0, msg
assert record_audio(tprg, BUILD / "tones.wav", cycles=7_000_000)
x, sr = load(BUILD / "tones.wav")
env, hop = envelope(x, sr)
on = next(i for i, v in enumerate(env) if v > 500) * hop
facts["tones"] = []
for k, reg in enumerate(TONES):
    t0 = on + k * 1.0 + 0.2
    meas = pitch(x, sr, t0, t0 + 0.6)
    facts["tones"].append({"reg": reg, "model_hz": round(reg * PAL / 2 ** 24, 1), "measured_hz": round(meas, 1)})
for t in facts["tones"]:
    assert abs(t["measured_hz"] - t["model_hz"]) / t["model_hz"] < 0.005, facts["tones"]

# ---- the command deck with a scripted joystick ---------------------------------------
src = rep(ed1, '!to "sid_command_deck.prg", cbm', '!cpu 6510\n!to "build/sid_command_deck.prg", cbm')
src = rep(src, "JOY2        = $dc00", "!ifdef TEST {\nJOY2        = test_joy\n} else {\nJOY2        = $dc00\n}")
src = rep(src, "    jsr audio_tick\n", "!ifdef TEST {\n    ldx tick              ; one script byte per frame\n    lda script,x\n    sta test_joy\n    inc tick\n}\n    jsr audio_tick\n")
src = rep(src, "mailbox:     !byte 0", """tick:        !byte 0
test_joy:    !byte $ff
!ifdef TEST {
script:                     ; one byte per frame (50 per second)
    !fill 25, $ff
    !byte $ef, $ef          ; fire  -> bell
    !fill 48, $ff
    !byte $f7, $f7          ; right -> pulse
    !fill 48, $ff
    !byte $fe, $fe          ; up    -> pickup
    !fill 48, $ff
    !byte $fb, $fb          ; left  -> laser
    !fill 48, $ff
    !byte $fd, $fd          ; down  -> filtered noise
    !fill 29, $ff
}
mailbox:     !byte 0""")
write_project(REPO / "sid_command_deck", {"src/main.asm": src})
rc, msg, prg, vs = build(REPO / "sid_command_deck")
assert rc == 0, msg
d = REPO / "sid_command_deck"
rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/deck_test.prg", "-f", "cbm",
                                        "--vicelabels", "build/deck_test.vs"))
assert rc == 0, msg
assert record_audio(d / "build/deck_test.prg", BUILD / "deck.wav", cycles=9_500_000, png=BUILD / "deck.png")
x, sr = load(BUILD / "deck.wav")
env, hop = envelope(x, sr)
loud = [i * hop for i, v in enumerate(env) if v > 1000 and i * hop > 0.1]   # skip the click at power-on
# event onsets: gaps of more than 0.3 s separate events
onsets = [loud[0]] + [b for a, b in zip(loud, loud[1:]) if b - a > 0.3]
names = ["bell (fire)", "pulse (right)", "pickup (up)", "laser (left)", "noise (down)"]
presets = {"bell (fire)": (0x3000, -64), "pulse (right)": (0x1200, 0), "pickup (up)": (0x1800, 128),
           "laser (left)": (0x6000, -512)}
facts["events"] = []
for nm, t in zip(names, onsets):
    e = {"event": nm, "onset_s": round(t, 2)}
    if nm in presets:
        start, delta = presets[nm]
        e["start_reg"], e["delta"] = start, delta
        e["points"] = []
        for off in (0.03, 0.09, 0.15):        # window centres after the onset
            frames = round(off / 0.02)          # one delta per frame (50 Hz)
            model = (start + delta * frames) * PAL / 2 ** 24
            meas = pitch(x, sr, t + off - 0.015, t + off + 0.015)
            e["points"].append({"t": off, "model_hz": round(model, 1), "measured_hz": round(meas, 1)})
    facts["events"].append(e)
t_end = onsets[4] + 0.7          # stop before the script wraps round
spectrogram(x, sr, BUILD / "fig_spectrum.png", fmax=3000, t_from=max(0, onsets[0] - 0.2), t_to=min(len(x) / sr, t_end))
facts["spectrum_window"] = [round(max(0, onsets[0] - 0.2), 2), round(min(len(x) / sr, t_end), 2)]
to_print(BUILD / "deck.png", BUILD / "fig_deck.png", scale=3, crop=None)
facts["size"] = prg.stat().st_size
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps(facts, indent=1))
