"""带音高的单音采样。全部用加法合成，音高精确，所以游戏里用 pitch_scale 移调不会和铺底打架。"""
import numpy as np

from synth import SR, highpass, lowpass, midi_hz, tvec

rng = np.random.default_rng(5)


def _ramp(t, a=0.003):
    return 1 - np.exp(-t / a)


def pluck(midi, dur=1.8):
    """竖琴：谐波按 1/n^1.25 递减，高次谐波衰减更快，开头带一点拨弦的噪声。"""
    t = tvec(dur)
    f = midi_hz(midi)
    out = np.zeros_like(t)
    for n in range(1, 14):
        if f * n > 11000:
            break
        out += (1.0 / n ** 1.25) * np.sin(2 * np.pi * f * n * t) * np.exp(-t / (0.9 / (1 + 0.55 * (n - 1))))
    out += lowpass(rng.standard_normal(len(t)), 3000) * np.exp(-t / 0.006) * 0.12
    return out * _ramp(t, 0.0015)


def marimba(midi, dur=1.2):
    """木琴：模态合成，频率比 1 : 3.9 : 9.2，高次模态很快衰减。"""
    t = tvec(dur)
    f = midi_hz(midi)
    out = np.sin(2 * np.pi * f * t) * np.exp(-t / 0.45)
    out += 0.45 * np.sin(2 * np.pi * f * 3.9 * t) * np.exp(-t / 0.09)
    out += 0.18 * np.sin(2 * np.pi * f * 9.2 * t) * np.exp(-t / 0.03)
    out += lowpass(rng.standard_normal(len(t)), 5000) * np.exp(-t / 0.004) * 0.15
    return out * _ramp(t, 0.001)


def bell(midi, dur=2.0):
    t = tvec(dur)
    f = midi_hz(midi)
    mod = np.sin(2 * np.pi * f * 3.5 * t) * 1.8 * np.exp(-t / 0.3)
    out = np.sin(2 * np.pi * f * t + mod) * np.exp(-t / 0.7)
    out += 0.3 * np.sin(2 * np.pi * f * 2.0 * t) * np.exp(-t / 0.4)
    return out * _ramp(t, 0.002)


def bass(midi, dur=1.0):
    t = tvec(dur)
    f = midi_hz(midi)
    saw = np.zeros_like(t)
    for n in range(1, 8):
        saw += np.sin(2 * np.pi * f * n * t) / n
    saw = lowpass(saw, 700 + 900 * np.exp(-t / 0.08), 1) if False else lowpass(saw, 900, 2)
    out = np.sin(2 * np.pi * f * t) * 0.9 + saw * 0.5
    return np.tanh(1.3 * out) * np.exp(-t / 0.55) * _ramp(t, 0.004)


def lead(midi, dur=1.0):
    """主旋律：明亮的略失谐锯齿，带慢起音。"""
    t = tvec(dur)
    f = midi_hz(midi)
    out = np.zeros_like(t)
    for det in (-0.07, 0.0, 0.07):
        ff = f * 2 ** (det / 12)
        for n in range(1, 10):
            out += np.sin(2 * np.pi * ff * n * t) / n
    out = lowpass(out / 3, 3500, 1)
    return out * np.exp(-t / 0.5) * _ramp(t, 0.012)
