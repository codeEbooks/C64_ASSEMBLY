"""Chapter 29: Final Fortress, the complete game. An autopilot (test build only) plays it through the
joystick byte; VICE logs every score, life lost, wave and game over; the sound is recorded at real
speed and analysed; the jiffy clock is measured.
First-edition faults found:
  * the SID volume register ($D418) was never set: the game made no sound at all;
  * the raster interrupt chained into the KERNAL's full IRQ handler, so the KERNAL ran 50 extra
    times a second: the jiffy clock (TI) ran about 1.8 times too fast while the game ran;
  * the gate-off wrote $10 (triangle) instead of $80 (noise), changing the timbre of every release."""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from c64env import ED2, ROOT, acme, record_audio, run_vice  # noqa: E402
from figures import side_by_side  # noqa: E402
from lablib import build, labels, write_project  # noqa: E402
from testfeed import events, monitor_file  # noqa: E402
import audio  # noqa: E402

REPO = ED2 / "repo" / "ch29"
BUILD = ED2 / "build" / "ch29"
BUILD.mkdir(parents=True, exist_ok=True)
SD = ROOT / "EDIZIONE_2/audit_ed1/en/programs/ch29_final_fortress"
ED1 = (SD / "final_fortress.asm").read_text(encoding="utf-8")
MANI = (SD / "final_fortress_manifest.txt").read_text(encoding="utf-8")
facts = {}
FRAME = 19656


def rep(s, a, b):
    assert a in s, a[:70]
    return s.replace(a, b, 1)


AUTOPILOT = """test_joy:           !byte $ff
!ifdef TEST {
; Test only: an autopilot that plays through the joystick byte. It walks under the first
; living enemy and fires in bursts; after a game over it presses fire to restart.
autopilot:
    inc ap_counter
    lda game_state
    beq ap_play
    lda ap_counter          ; game over: fire for 8 frames out of 128
    and #$78
    bne ap_idle
    lda #$ef
    sta test_joy
    rts
ap_idle:
    lda #$ff
    sta test_joy
    rts
ap_play:
    ldx #0
-   lda enemy_alive,x
    bne +
    inx
    cpx #ENEMY_COUNT
    bne -
    ldx #0
+   lda #$ff
    sta ap_joy
    lda player_x
    cmp enemy_x,x
    beq ap_fire
    bcs ap_left
    lda #$f7                ; right
    sta ap_joy
    jmp ap_fire
ap_left:
    lda #$fb                ; left
    sta ap_joy
ap_fire:
    lda ap_counter          ; fire 8 frames, release 8 frames
    and #8
    beq +
    lda ap_joy
    and #$ef
    sta ap_joy
+   lda ap_joy
    sta test_joy
    rts
ap_counter: !byte 0
ap_joy:     !byte $ff
}
"""


def add_test(s, name):
    s = rep(s, '!to "final_fortress.prg", cbm', f'!cpu 6510\n!to "build/{name}.prg", cbm')
    s = rep(s, "JOY2        = $dc00", "!ifdef TEST {\nJOY2        = test_joy\n} else {\nJOY2        = $dc00\n}")
    s = rep(s, "    dec frame_flag\n", "    dec frame_flag\n!ifdef TEST {\n    jsr autopilot\n}\n")
    s = rep(s, "frame_flag:         !byte 0", AUTOPILOT + "frame_flag:         !byte 0")
    return s


e2 = ED1
e2 = rep(e2, """    inc frame_flag
    lda sound_timer
    beq @chain
    dec sound_timer
    bne @chain
    lda #$10
    sta SID+4
@chain:
    jmp (old_irq)
""", """    inc frame_flag
    lda sound_timer
    beq @done
    dec sound_timer
    bne @done
    lda #$80                ; gate off, same waveform: the release keeps its sound
    sta SID+4
@done:
    jmp $ea81               ; raster interrupt: restore Y, X, A and RTI; no KERNAL work
@chain:
    jmp (old_irq)           ; the CIA timer's interrupt: the KERNAL's usual 60 Hz work
""")
e2 = rep(e2, "start_sound:\n    tax\n", "start_sound:\n    tax\n    lda #$0f                ; master volume: 0 after power-on, nothing is audible without it\n"
         "    sta SID+24\n")
e2 = rep(e2, "    jsr check_collisions\n    jsr draw_objects\n",
         "    jsr check_collisions\n    lda game_state          ; the last life went in this frame: leave the sprites off\n"
         "    bne +                   ; (game_over switched them off for the game-over text)\n    jsr draw_objects\n+\n")
NAMES = {"ed1": "final_fortress_ed1", "ed2": "final_fortress"}
for ed, src in (("ed1", ED1), ("ed2", e2)):
    d = REPO / NAMES[ed]
    write_project(d, {"src/main.asm": add_test(src, NAMES[ed]),
                      "final_fortress_manifest.txt": MANI.replace("final_fortress.prg", f"{NAMES[ed]}.prg")})
    rc, msg, prg, vs = build(d)
    assert rc == 0, msg
    facts[f"{ed}_size"] = prg.stat().st_size
    rc, msg = acme("src/main.asm", None, d, ("-DTEST=1", "-o", "build/test.prg", "-f", "cbm", "--vicelabels", "build/test.vs"))
    assert "Error" not in msg, msg
facts["manifest_size"] = 1729

# ---- the autopilot's games ------------------------------------------------------------------------------------
runs = {}
for ed in ("ed1", "ed2"):
    d = REPO / NAMES[ed]
    lb = labels(d / "build/test.vs")
    names = {1: "score", 2: "life", 3: "wave", 4: "over", 5: "new", 6: "frame"}
    monitor_file(BUILD / "mon.txt", [(lb["add_score"], None), (lb["lose_life"], None), (lb["spawn_wave"], None),
                                     (lb["game_over"], None), (lb["new_game"], None),
                                     (lb["autopilot"], f"m 00a0 00a2")])
    run_vice(None, cycles=120_000_000, autostart=d / "build/test.prg", moncommands=BUILD / "mon.txt",
             monlog=BUILD / f"mon_{ed}.log", timeout=900)
    ev = events((BUILD / f"mon_{ed}.log").read_text(encoding="latin-1"), names)
    frames = [e for e in ev if e["name"] == "frame"]
    t0 = frames[0]["cycle"]
    log = [{"event": e["name"], "frame": round((e["cycle"] - t0) / FRAME), "cycle": e["cycle"]} for e in ev
           if e["name"] != "frame"]
    jiffies = [(f["cycle"], f["mem"][0] << 16 | f["mem"][1] << 8 | f["mem"][2]) for f in frames]
    c0, j0 = jiffies[50]
    c1, j1 = jiffies[-1]
    secs = (c1 - c0) / 985248
    runs[ed] = log
    facts[f"{ed}_jiffies_per_second"] = round((j1 - j0) / secs, 1)
    facts[f"{ed}_summary"] = {k: sum(1 for x in log if x["event"] == k) for k in ("score", "life", "wave", "over", "new")}
    facts[f"{ed}_frames_logged"] = len(frames)
    print(ed, facts[f"{ed}_summary"], facts[f"{ed}_jiffies_per_second"])
facts["ed2_events"] = [{k: v for k, v in x.items() if k != "cycle"} for x in runs["ed2"][:40]]

# ---- screenshots ------------------------------------------------------------------------------------------------
r2 = runs["ed2"]
first_score = next(x for x in r2 if x["event"] == "score")
over = next(x for x in r2 if x["event"] == "over")
for name, cyc in (("play", first_score["cycle"] + 20 * FRAME), ("over", over["cycle"] + 3 * FRAME)):
    run_vice(BUILD / f"{name}.png", cycles=cyc, autostart=REPO / NAMES["ed2"] / "build/test.prg", timeout=600)
side_by_side([BUILD / "play.png", BUILD / "over.png"], BUILD / "fig_game.png", scale=2)
facts["shots"] = {"play_frame": first_score["frame"] + 20, "over_frame": over["frame"] + 3}

# ---- sound: the first 12 seconds of the autopilot's game, both editions -----------------------------------------------
for ed in ("ed1", "ed2"):
    wav = BUILD / f"sound_{ed}.wav"
    record_audio(REPO / NAMES[ed] / "build/test.prg", wav, cycles=14_000_000, timeout=120)
    x, sr = audio.load(wav)
    import numpy as np  # noqa: E402
    seg = x[int(2.5 * sr):]
    facts[f"{ed}_audio_rms"] = float(np.sqrt(np.mean(seg.astype(float) ** 2)))
    facts[f"{ed}_audio_peak"] = int(np.max(np.abs(seg)))
    if ed == "ed2":
        audio.spectrogram(x, sr, BUILD / "fig_sound.png", fmax=8000, t_from=2.5, t_to=12.0, dyn=60)
print({k: facts[k] for k in ("ed1_audio_rms", "ed2_audio_rms", "ed1_audio_peak", "ed2_audio_peak")})
(BUILD / "facts.json").write_text(json.dumps(facts, indent=1), encoding="utf-8")
print(json.dumps({k: v for k, v in facts.items() if k != "ed2_events"}, indent=1))
