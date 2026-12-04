"""鼓、打击类和效果音。每个函数返回单声道 float 数组。"""
import numpy as np

from synth import SR, highpass, lowpass, tvec

rng = np.random.default_rng(3)


def kick():
    t = tvec(0.55)
    f = 46 + 130 * np.exp(-t / 0.028)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.16) * (1 - np.exp(-t / 0.002))
    click = lowpass(rng.standard_normal(len(t)), 4200) * np.exp(-t / 0.004) * 0.3
    return np.tanh(1.7 * (body + click))


def snare():
    t = tvec(0.35)
    tone = np.sin(2 * np.pi * (190 + 60 * np.exp(-t / 0.02)) * t) * np.exp(-t / 0.06)
    noise = highpass(rng.standard_normal(len(t)), 1800) * np.exp(-t / 0.09)
    return np.tanh(1.4 * (0.55 * tone + 0.9 * noise))


def hat(open_=False):
    t = tvec(0.4 if open_ else 0.08)
    x = highpass(rng.standard_normal(len(t)), 7000, 2)
    for f in (3100, 4170, 5630, 6890):
        x += 0.15 * np.sign(np.sin(2 * np.pi * f * t))
    return highpass(x, 6500) * np.exp(-t / (0.12 if open_ else 0.018))


def tom(f0):
    t = tvec(0.5)
    f = f0 + 0.6 * f0 * np.exp(-t / 0.04)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.18) * (1 - np.exp(-t / 0.002))


def crash():
    t = tvec(1.8)
    x = highpass(rng.standard_normal(len(t)), 3500, 2)
    return x * (np.exp(-t / 0.55) * 0.8 + np.exp(-t / 0.05) * 0.5)


def clap():
    out = np.zeros(int(0.5 * SR))
    for i, off in enumerate((0.0, 0.011, 0.021, 0.034)):
        n = int(0.12 * SR)
        x = highpass(rng.standard_normal(n), 900) * np.exp(-tvec(0.12) / (0.012 if i < 3 else 0.09))
        s = int(off * SR)
        out[s:s + n] += x
    return lowpass(out, 7500)


def shaker():
    t = tvec(0.1)
    x = highpass(lowpass(rng.standard_normal(len(t)), 9000), 4500)
    return x * np.minimum(t / 0.012, 1.0) * np.exp(-t / 0.03)


def boom():
    """全场重音：低频下坠加噪声，1.4 秒。"""
    t = tvec(1.4)
    f = 38 + 120 * np.exp(-t / 0.09)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.5)
    air = lowpass(rng.standard_normal(len(t)), 2400) * np.exp(-t / 0.25) * 0.4
    return np.tanh(1.6 * (body + air))


def riser(dur=2.14):
    """噪声上扫，蓄力用。分块低通，截止频率随时间升高。"""
    n = int(dur * SR)
    x = rng.standard_normal(n)
    out = np.zeros(n)
    blocks = 40
    for b in range(blocks):
        s, e = b * n // blocks, (b + 1) * n // blocks
        out[s:e] = lowpass(x[s:e], 300 + 9000 * (b / blocks) ** 2)
    env = np.linspace(0.05, 1.0, n) ** 1.6
    return out * env


def whoosh():
    n = int(0.7 * SR)
    t = np.arange(n) / SR
    x = rng.standard_normal(n)
    out = np.zeros(n)
    for b in range(28):
        s, e = b * n // 28, (b + 1) * n // 28
        out[s:e] = lowpass(x[s:e], 400 + 6000 * np.sin(np.pi * b / 28))
    return out * np.sin(np.pi * np.clip(t / 0.7, 0, 1)) ** 1.4


def cheer(dur=2.6):
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = lowpass(highpass(rng.standard_normal(n), 400), 3200, 2)
    am = 0.6 + 0.4 * np.sin(2 * np.pi * 7 * t + 3 * np.sin(2 * np.pi * 1.3 * t))
    return x * am * np.minimum(t / 0.3, 1.0) * np.exp(-t / 1.4)


def tick(hi=False):
    t = tvec(0.05)
    f = 1900.0 if hi else 1250.0
    return np.sin(2 * np.pi * f * t) * np.exp(-t / 0.012)
