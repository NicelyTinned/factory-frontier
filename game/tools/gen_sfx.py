#!/usr/bin/env python3
"""Synthesises the Factory Frontier sound effects into snd/*.wav (16-bit mono, 44.1 kHz).

Run from the game/ folder:  python3 tools/gen_sfx.py      Needs: numpy.
"""
import os
import wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "snd")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(1234)


def t_axis(sec):
    return np.arange(int(SR * sec)) / SR


def decay(t, rate, attack=0.002):
    env = np.exp(-t * rate)
    a = np.clip(t / attack, 0, 1)
    return env * a


def tone(sec, f0, f1=None, shape="sine", rate=12.0, attack=0.002, vib=0.0):
    """Frequency-swept oscillator with an exponential decay envelope."""
    t = t_axis(sec)
    f1 = f0 if f1 is None else f1
    freq = f0 * (f1 / f0) ** (t / sec) if f0 > 0 and f1 > 0 else f0 + (f1 - f0) * t / sec
    if vib:
        freq = freq * (1 + vib * np.sin(2 * np.pi * 6 * t))
    phase = 2 * np.pi * np.cumsum(freq) / SR
    if shape == "sine":
        w = np.sin(phase)
    elif shape == "square":
        w = np.sign(np.sin(phase)) * 0.6
    elif shape == "tri":
        w = 2 / np.pi * np.arcsin(np.sin(phase))
    elif shape == "saw":
        w = 2 * ((phase / (2 * np.pi)) % 1) - 1
    else:
        raise ValueError(shape)
    return w * decay(t, rate, attack)


def noise(sec, rate=30.0, lp=None, hp=None):
    t = t_axis(sec)
    n = rng.standard_normal(len(t))
    if lp:   # crude one-pole low-pass
        a = np.exp(-2 * np.pi * lp / SR)
        out = np.empty_like(n)
        acc = 0.0
        for i, v in enumerate(n):
            acc = (1 - a) * v + a * acc
            out[i] = acc
        n = out / (np.max(np.abs(out)) + 1e-9)
    if hp:
        a = np.exp(-2 * np.pi * hp / SR)
        out = np.empty_like(n)
        prev_in = prev_out = 0.0
        for i, v in enumerate(n):
            prev_out = a * (prev_out + v - prev_in)
            prev_in = v
            out[i] = prev_out
        n = out / (np.max(np.abs(out)) + 1e-9)
    return n * decay(t, rate, 0.0005)


def mix(*parts, length=None):
    n = max(int(off * SR) + len(p) for p, off in parts) if length is None else length
    out = np.zeros(n)
    for p, off in parts:
        s = int(off * SR)
        e = min(n, s + len(p))
        if s < n:
            out[s:e] += p[: e - s]
    return out


def echo(x, delay, gain, taps=3):
    out = np.zeros(len(x) + int(SR * delay * taps) + 1)
    out[: len(x)] += x
    for i in range(1, taps + 1):
        s = int(SR * delay * i)
        out[s: s + len(x)] += x * (gain ** i)
    return out


def finish(x, name, peak=0.82, fade=0.006):
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    f = int(SR * fade)
    x[-f:] *= np.linspace(1, 0, f)
    data = (np.clip(x, -1, 1) * 32767).astype("<i2")
    path = os.path.join(OUT, name)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    print(f"{name:16s} {len(x) / SR:5.2f}s")


def main():
    # soft UI tick
    click = mix((tone(0.07, 1500, 1000, "tri", rate=70), 0), (noise(0.012, 300, hp=2500) * 0.35, 0))
    finish(click, "ui_click.wav", 0.7)

    # placing a building: heavy thunk, metal clank, tiny rattle
    thunk = tone(0.22, 150, 55, "sine", rate=16)
    clank = tone(0.30, 880, 860, "sine", rate=14) * 0.35 + tone(0.30, 1760, 1720, "sine", rate=18) * 0.18 \
        + tone(0.30, 2410, 2400, "sine", rate=22) * 0.10
    dust = noise(0.16, 26, lp=3500)
    build = mix((thunk, 0), (clank, 0.012), (dust * 0.45, 0))
    finish(build, "build.wav", 0.86)

    # selling goods: two-note coin chime with a sparkle tail
    c1 = tone(0.34, 1318.5, None, "tri", rate=9) + tone(0.34, 2637, None, "sine", rate=14) * 0.3
    c2 = tone(0.60, 1760, None, "tri", rate=5.5) + tone(0.60, 3520, None, "sine", rate=9) * 0.28
    cash = mix((c1, 0), (c2, 0.075), (noise(0.18, 18, hp=6000) * 0.12, 0.075))
    finish(cash, "cash.wav", 0.8)

    # removing a building: downward sweep with crumble
    delete = mix((tone(0.20, 520, 130, "saw", rate=12) * 0.5, 0),
                 (noise(0.26, 11, lp=2800) * 0.5, 0.01), (tone(0.14, 110, 70, "sine", rate=14), 0.03))
    finish(delete, "delete.wav", 0.8)

    # can't do that: low double buzz
    b = tone(0.11, 170, 150, "square", rate=9) * 0.55 + tone(0.11, 170, 150, "tri", rate=9)
    error = mix((b, 0), (b, 0.13))
    finish(error, "error.wav", 0.7)

    # connecting a cable: electric zap that rises, plus crackle
    zap = tone(0.20, 300, 2200, "saw", rate=7, attack=0.001) * 0.4
    crackle = noise(0.20, 14, hp=3000) * np.where(rng.random(int(SR * 0.20)) > 0.7, 1.0, 0.1)
    snap = tone(0.10, 1200, 600, "tri", rate=28)
    wire = mix((zap, 0), (crackle * 0.35, 0), (snap, 0.17))
    finish(wire, "wire.wav", 0.75)

    # cable cut: the zap in reverse, lower
    cut = mix((tone(0.16, 1700, 220, "saw", rate=11) * 0.4, 0), (noise(0.12, 25, hp=2500) * 0.3, 0))
    finish(cut, "wire_cut.wav", 0.7)

    # research complete: rising major arpeggio with a shimmer
    notes = [523.25, 659.25, 783.99, 1046.5]
    parts = []
    for i, f in enumerate(notes):
        parts.append((tone(0.5, f, None, "tri", rate=6) * 0.7 + tone(0.5, f * 2, None, "sine", rate=9) * 0.2, i * 0.085))
    research = echo(mix(*parts), 0.11, 0.35, 2)
    finish(research, "research.wav", 0.8)

    # upgrade: quick power-up sweep + ding
    up = mix((tone(0.22, 330, 990, "square", rate=6) * 0.35, 0),
             (tone(0.45, 1320, None, "tri", rate=6), 0.18),
             (tone(0.45, 1980, None, "sine", rate=9) * 0.3, 0.18))
    finish(up, "upgrade.wav", 0.78)

    # buying from the shop: register-style tick + tiny coin
    buy = mix((tone(0.05, 900, 1400, "tri", rate=50), 0), (tone(0.28, 1568, None, "tri", rate=11), 0.045),
              (noise(0.04, 80, hp=5000) * 0.3, 0.045))
    finish(buy, "buy.wav", 0.75)

    # low power warning: two descending soft beeps
    beep = tone(0.16, 620, 560, "sine", rate=7) + tone(0.16, 1240, 1120, "sine", rate=11) * 0.2
    warn = mix((beep, 0), (beep * 0.85, 0.2))
    finish(warn, "power_low.wav", 0.6)


if __name__ == "__main__":
    main()
