"""循环采样。基频取整数 Hz，周期取整秒，所有谐波在循环点相位吻合。
噪声也按周期平铺；滤波器会有起振过渡，所以渲染三个周期、取中间一个，保证首尾严格相接。"""
import numpy as np

from synth import SR, highpass, lowpass, midi_hz

rng = np.random.default_rng(9)
REPS = 3


def _loop(period, body):
    """body(t, noise) -> 信号。noise(lo, hi) 返回按周期平铺的带通噪声。"""
    n = int(period * SR)
    t = np.arange(n * REPS) / SR
    base = rng.standard_normal(n)

    def noise(lo, hi):
        x = np.tile(base, REPS)
        return lowpass(highpass(x, lo), hi)

    return body(t, noise)[n:2 * n]


def accordion(midi, sec=2.0):
    """风琴簧片：两组略失谐（相差 1 Hz，周期 1 秒）的方波谐波，加一点呼吸噪声。"""
    f = round(midi_hz(midi))

    def body(t, noise):
        out = np.zeros_like(t)
        for ff in (f, f + 1.0):
            for n in range(1, 16):
                out += (1.0 / n) * (1.0 if n % 2 else 0.45) * np.sin(2 * np.pi * ff * n * t)
        out *= 0.5 + 0.05 * np.sin(2 * np.pi * 3 * t)
        out += noise(1500, 6000) * 0.05
        return lowpass(out, 5200)

    return _loop(sec, body)


def accordion_chord(midis, sec=2.0):
    """三和弦加低八度根音。"""
    x = sum(accordion(m, sec) for m in midis) + 0.6 * accordion(midis[0] - 12, sec)
    return x


def bow(midi, sec=1.0):
    """弓弦：锯齿波，5 Hz 相位颤音，高频用低通收一点。"""
    f = round(midi_hz(midi))

    def body(t, noise):
        vib = 0.8 * np.sin(2 * np.pi * 5 * t)
        out = np.zeros_like(t)
        for n in range(1, 24):
            if f * n > 12000:
                break
            out += np.sin(2 * np.pi * f * n * t + vib * 0.3) / n
        out += noise(2500, 9000) * 0.02
        return lowpass(out, 4200)

    return _loop(sec, body)


def wind(midi, sec=1.0):
    """长笛：以基频和二次谐波为主，加带通的气声。"""
    f = round(midi_hz(midi))

    def body(t, noise):
        out = np.sin(2 * np.pi * f * t) + 0.32 * np.sin(2 * np.pi * 2 * f * t) + 0.1 * np.sin(2 * np.pi * 3 * f * t)
        out += noise(2000, 7000) * 0.09
        return out * (0.9 + 0.1 * np.sin(2 * np.pi * 5 * t))

    return _loop(sec, body)


def bellows_air(sec=1.0):
    """手风琴拉动风箱的气声。"""
    return _loop(sec, lambda t, noise: noise(700, 3800) * 0.6)
