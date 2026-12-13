"""Renders the web game's synthesized sound effects to OGG files in assets/audio/sfx/.

The web game builds every sound at play time with the Web Audio API (`sfx()` in
tools/reference/grayhaven_web.html). This script follows the same recipes offline:

  shot, eshot, crash   white noise with a power-law fade, through a low-pass biquad
  hit, zap, alarm      square wave       } pitch glides exponentially over 0.18 s,
  swish                sawtooth          } volume falls exponentially to 0.001 at 0.2 s,
  arrest, ping         triangle          } stopped at 0.22 s

Volumes are baked in, so the game plays every file at volume 1. These are first versions
to be replaced by better recordings later (see the design plan).

Usage:  python tools/audio/make_sfx.py      (needs numpy and ffmpeg on the PATH)
"""
import math
import pathlib
import subprocess
import tempfile
import wave

import numpy as np

RATE = 44100
OVERSAMPLE = 8
OUT = pathlib.Path(__file__).resolve().parents[2] / "assets" / "audio" / "sfx"


def lowpass(x, cutoff, rate=RATE, q_db=1.0):
    """Web Audio's lowpass BiquadFilter (RBJ cookbook; its Q is given in dB, default 1)."""
    q = 10 ** (q_db / 20)
    w0 = 2 * math.pi * cutoff / rate
    alpha = math.sin(w0) / (2 * q)
    cw = math.cos(w0)
    b0, b1, b2 = (1 - cw) / 2, 1 - cw, (1 - cw) / 2
    a0, a1, a2 = 1 + alpha, -2 * cw, 1 - alpha
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    y = np.zeros_like(x)
    x1 = x2 = y1 = y2 = 0.0
    for i, xi in enumerate(x):
        yi = b0 * xi + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, xi, y1, yi
        y[i] = yi
    return y


def noise_burst(length, power, cutoff, gain, seed):
    """`d[i] = (rand*2-1) * (1 - i/n)^power`, low-passed, times gain."""
    n = int(RATE * length)
    rng = np.random.default_rng(seed)
    d = (rng.random(n) * 2 - 1) * (1 - np.arange(n) / n) ** power
    return lowpass(d, cutoff) * gain


def exp_ramp(v0, v1, t, t1):
    """Web Audio exponentialRampToValueAtTime from v0 at 0 to v1 at t1, then held."""
    k = np.clip(t / t1, 0, 1)
    return v0 * (v1 / v0) ** k


def tone(wave_type, f0, f1, g0):
    """An oscillator gliding f0 -> f1 over 0.18 s, gain g0 -> 0.001 over 0.2 s, stopped at 0.22 s.

    Rendered oversampled and averaged down, which keeps the square and saw edges from
    aliasing badly (the browser's oscillators are band-limited)."""
    n = int(RATE * 0.22) * OVERSAMPLE
    t = np.arange(n) / (RATE * OVERSAMPLE)
    freq = exp_ramp(f0, f1, t, 0.18)
    phase = np.cumsum(freq) / (RATE * OVERSAMPLE) % 1.0
    if wave_type == "square":
        w = np.where(phase < 0.5, 1.0, -1.0)
    elif wave_type == "sawtooth":
        w = 2 * phase - 1
    else:  # triangle
        w = 1 - 4 * np.abs(phase - 0.5)
    w *= exp_ramp(g0, 0.001, t, 0.2)
    return w.reshape(-1, OVERSAMPLE).mean(axis=1)


# name -> samples; numbers from the web game's sfx()
SOUNDS = {
    "shot": lambda: noise_burst(0.16, 3, 2400, 0.32, 1),
    "eshot": lambda: noise_burst(0.16, 3, 1300, 0.18, 2),
    "crash": lambda: noise_burst(0.3, 2, 600, 0.45, 3),
    "hit": lambda: tone("square", 180, 90, 0.12),
    "zap": lambda: tone("square", 1600, 1100, 0.12),
    "alarm": lambda: tone("square", 880, 660, 0.04),
    "swish": lambda: tone("sawtooth", 420, 90, 0.12),
    "arrest": lambda: tone("triangle", 520, 880, 0.12),
    "ping": lambda: tone("triangle", 900, 90, 0.05),
}


def write_wav(path, samples):
    pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2")
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm.tobytes())


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for name, make in SOUNDS.items():
            wav = pathlib.Path(tmp) / f"{name}.wav"
            write_wav(wav, make())
            ogg = OUT / f"{name}.ogg"
            subprocess.run(
                ["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "5", str(ogg)],
                check=True,
            )
            print(f"{ogg.name}: {ogg.stat().st_size} bytes")


if __name__ == "__main__":
    main()
