"""Audio measurements on VICE WAV recordings: pitch over time and a grey spectrogram."""
import wave
import numpy as np
from PIL import Image, ImageDraw


def load(path):
    w = wave.open(str(path))
    x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(float)
    return x, w.getframerate()


def pitch(x, sr, t0, t1, fmin=60, fmax=4000):
    """Strongest frequency between t0 and t1 seconds (Hann window, zero-padded FFT)."""
    seg = x[int(t0 * sr):int(t1 * sr)]
    n = 1 << 18
    X = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), n))
    f = np.fft.rfftfreq(n, 1 / sr)
    band = (f > fmin) & (f < fmax)
    return float(f[band][np.argmax(X[band])])


def envelope(x, sr, hop=0.005):
    h = int(hop * sr)
    return np.array([np.abs(x[i:i + h]).max() for i in range(0, len(x) - h, h)]), hop


def spectrogram(x, sr, png, fmax=3000, width=1400, height=420, t_from=0.0, t_to=None, dyn=60):
    t_to = t_to or len(x) / sr
    seg = x[int(t_from * sr):int(t_to * sr)]
    n = 2048
    hop = max(1, (len(seg) - n) // width)
    f = np.fft.rfftfreq(n, 1 / sr)
    keep = f <= fmax
    cols = []
    for i in range(0, len(seg) - n, hop):
        cols.append(np.abs(np.fft.rfft(seg[i:i + n] * np.hanning(n)))[keep])
    S = np.array(cols).T
    S = 20 * np.log10(S + 1)
    S = np.clip((S - (S.max() - dyn)) / dyn, 0, 1)
    img = Image.fromarray((255 * (1 - S[::-1])).astype(np.uint8)).resize((width, height))
    canvas = Image.new("L", (width + 60, height + 30), 255)
    canvas.paste(img, (60, 0))
    d = ImageDraw.Draw(canvas)
    for hz in range(0, fmax + 1, 500):
        y = int(height - hz / fmax * height)
        d.line([(54, y), (60, y)], fill=0)
        d.text((4, max(0, y - 6)), f"{hz}", fill=0)
    secs = t_to - t_from
    for s in range(int(secs) + 1):
        x0 = 60 + int(s / secs * width)
        d.line([(x0, height), (x0, height + 6)], fill=0)
        d.text((x0 - 3, height + 10), f"{s}s", fill=0)
    canvas.save(png, dpi=(300, 300))
