"""Renders the web game's synthesized sound effects to OGG files in assets/audio/sfx/.

The web game builds every sound at play time with the Web Audio API (`sfx()` in
tools/reference/grayhaven_web.html). This script follows the same recipes offline:

  shot, eshot, crash   white noise with a power-law fade, through a low-pass biquad
  hit, zap, alarm      square wave       } pitch glides exponentially over 0.18 s,
  swish                sawtooth          } volume falls exponentially to 0.001 at 0.2 s,
  arrest, ping         triangle          } stopped at 0.22 s
  radio                not in the web game: radio static (see radio_static)
  tune                 not in the web game: a 60 ms tick of static as the radio dial clicks

Volumes are baked in, so the game plays every file at volume 1. These are first versions
to be replaced by better recordings later (see the design plan).

Usage:  python tools/audio/make_sfx.py [name ...]   (needs numpy and ffmpeg on the PATH;
        names render just those sounds)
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


def highpass(x, cutoff, rate=RATE):
    """A one-pole high-pass: takes the rumble out of the static."""
    a = 1 / (1 + 2 * math.pi * cutoff / rate)
    y = np.zeros_like(x)
    prev_x = prev_y = 0.0
    for i, xi in enumerate(x):
        prev_y = a * (prev_y + xi - prev_x)
        prev_x = xi
        y[i] = prev_y
    return y


def radio_static(seed=7):
    """A walkie-talkie keying up: a crackly burst of band-limited static (300 Hz to 3 kHz,
    like a radio's speaker) that flutters in 4 to 22 ms grains, with a few sharp pops, and
    a louder squelch tail that cuts off. About 0.42 s."""
    n = int(RATE * 0.42)
    rng = np.random.default_rng(seed)
    hiss = highpass(lowpass(rng.random(n) * 2 - 1, 3000), 300)
    hiss /= np.abs(hiss).max()
    # the flutter: short grains at random levels
    flutter = np.zeros(n)
    i = 0
    while i < n:
        g = int(RATE * rng.uniform(0.004, 0.022))
        flutter[i:i + g] = rng.uniform(0.25, 1.0)
        i += g
    flutter = np.convolve(flutter, np.ones(64) / 64, mode="same")  # no clicks between grains
    # pops: single-sample spikes, rung through the band
    pops = np.zeros(n)
    for at in rng.integers(0, n - 200, 9):
        pops[at] = rng.choice([-1, 1]) * rng.uniform(2, 4)
    pops = lowpass(pops, 2500)
    # the shape: quick key-up, a dip, then the squelch tail that ends hard
    t = np.arange(n) / RATE
    env = np.clip(t / 0.012, 0, 1) * (0.75 + 0.25 * np.cos(2 * math.pi * t / 0.42))
    env *= np.where(t > 0.3, 1.35, 1.0) * np.clip((0.42 - t) / 0.02, 0, 1)
    return (hiss * flutter + pops) * env * 0.16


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
    "radio": radio_static,
    "tune": lambda: highpass(noise_burst(0.06, 2, 3200, 0.1, 11), 500),
}


def write_wav(path, samples):
    pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2")
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm.tobytes())


def main(names):
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for name, make in SOUNDS.items():
            if names and name not in names:
                continue
            wav = pathlib.Path(tmp) / f"{name}.wav"
            write_wav(wav, make())
            ogg = OUT / f"{name}.ogg"
            subprocess.run(
                ["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "5", str(ogg)],
                check=True,
            )
            print(f"{ogg.name}: {ogg.stat().st_size} bytes")


if __name__ == "__main__":
    import sys

    main(sys.argv[1:])
