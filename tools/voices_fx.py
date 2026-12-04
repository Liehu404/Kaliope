"""特效采样与铺底用的音色：闪光、上扫、确认音、铺底音、玻璃音。"""
import numpy as np

from synth import SR, highpass, lowpass, midi_hz, tvec

rng = np.random.default_rng(21)


def shine():
    """准击的加成层：几颗高频小铃快速错开，0.45 秒。"""
    t = tvec(0.45)
    out = np.zeros_like(t)
    for k, f in enumerate((2637, 3136, 3951, 5274)):
        s = int(k * 0.018 * SR)
        tt = t[: len(t) - s]
        out[s:] += np.sin(2 * np.pi * f * tt) * np.exp(-tt / 0.09) * (0.8 - 0.12 * k)
    out += highpass(rng.standard_normal(len(t)), 6000) * np.exp(-t / 0.03) * 0.12
    return out * (1 - np.exp(-t / 0.0015))


def swell():
    """短促的向上噪声涌起，0.6 秒，用于换位和提示。"""
    n = int(0.6 * SR)
    x = rng.standard_normal(n)
    out = np.zeros(n)
    for b in range(24):
        s, e = b * n // 24, (b + 1) * n // 24
        out[s:e] = lowpass(x[s:e], 500 + 7000 * (b / 24) ** 2)
    env = np.sin(np.pi * 0.5 * np.linspace(0, 1, n)) ** 2 * np.linspace(1, 0.15, n) ** 0.5
    return out * env


def ping():
    """界面确认音：两个音相差纯四度，0.5 秒。"""
    t = tvec(0.5)
    a = np.sin(2 * np.pi * 1318.5 * t) * np.exp(-t / 0.12)
    b = np.sin(2 * np.pi * 1760.0 * np.maximum(t - 0.07, 0)) * np.exp(-np.maximum(t - 0.07, 0) / 0.2) * (t > 0.07)
    return (a + 0.8 * b) * (1 - np.exp(-t / 0.002))


def pad_note(midi, dur, cutoff, att=0.45, rel=1.2):
    """铺底音：三份失谐的谐波叠加，按 1/n 衰减，低通到 cutoff。"""
    t = tvec(dur + rel)
    f = midi_hz(midi)
    out = np.zeros_like(t)
    for det in (-9, 0, 9):
        ff = f * 2 ** (det / 1200)
        for n in range(1, 14):
            if ff * n > 9000:
                break
            out += np.sin(2 * np.pi * ff * n * t + n * det) / n ** 1.1
    out = lowpass(out / 3, cutoff, 2)
    env = np.minimum(t / att, 1.0) ** 1.5
    env *= np.where(t > dur, np.exp(-(t - dur) / (rel * 0.4)), 1.0)
    return out * env


def sub_note(midi, dur):
    t = tvec(dur + 0.6)
    f = midi_hz(midi)
    env = np.minimum(t / 0.12, 1.0) * np.where(t > dur, np.exp(-(t - dur) / 0.15), 1.0)
    return (np.sin(2 * np.pi * f * t) + 0.25 * np.sin(2 * np.pi * 2 * f * t)) * env


def glass(midi, dur=1.4):
    """玻璃音：正弦加一点 FM，起音很快，用在铺底的闪烁琶音上。"""
    t = tvec(dur)
    f = midi_hz(midi)
    mod = np.sin(2 * np.pi * f * 2.0 * t) * 0.9 * np.exp(-t / 0.15)
    out = np.sin(2 * np.pi * f * t + mod) * np.exp(-t / 0.45)
    out += 0.25 * np.sin(2 * np.pi * f * 3.0 * t) * np.exp(-t / 0.2)
    return out * (1 - np.exp(-t / 0.002))


def air_swell(dur, start_cut=400, end_cut=7000):
    """渐强的空气噪声，倒放吸入感，用在段落过渡前。"""
    n = int(dur * SR)
    x = rng.standard_normal(n)
    out = np.zeros(n)
    blocks = max(8, int(dur * 12))
    for b in range(blocks):
        s, e = b * n // blocks, (b + 1) * n // blocks
        out[s:e] = lowpass(x[s:e], start_cut + (end_cut - start_cut) * (b / blocks) ** 2)
    return out * np.linspace(0.0, 1.0, n) ** 2.2


def sub_drop(dur=1.2):
    """段落起点的低频下坠。"""
    t = tvec(dur)
    f = 36 + 40 * np.exp(-t / 0.25)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.55) * (1 - np.exp(-t / 0.004))
