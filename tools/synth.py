"""合成小工具：滤波、混响、摆放、写文件。只依赖 numpy 和 scipy。"""
import subprocess
import wave

import numpy as np
from scipy.signal import lfilter

SR = 44100


def midi_hz(n):
    return 440.0 * 2 ** ((n - 69) / 12)


def tvec(seconds):
    return np.arange(int(seconds * SR)) / SR


def lowpass(x, fc, passes=1):
    a = 1 - np.exp(-2 * np.pi * fc / SR)
    for _ in range(passes):
        x = lfilter([a], [1, -(1 - a)], x)
    return x


def highpass(x, fc, passes=1):
    for _ in range(passes):
        x = x - lowpass(x, fc)
    return x


def peak_normalize(x, peak):
    return x * (peak / (np.max(np.abs(x)) + 1e-9))


def place(buf, sig, start, gain=1.0, pan=0.0):
    """把单声道信号按恒功率声像加到立体声缓冲区的 start 秒处。"""
    i = int(start * SR)
    if i >= buf.shape[0]:
        return
    j = min(i + len(sig), buf.shape[0])
    seg = sig[: j - i] * gain
    angle = (pan + 1) * np.pi / 4
    buf[i:j, 0] += seg * np.cos(angle)
    buf[i:j, 1] += seg * np.sin(angle)


def _comb(x, d, g):
    """y[n] = x[n] + g * y[n-d]，按 d 个样本一块递推，比稀疏 lfilter 快得多。"""
    y = x.copy()
    for s in range(d, len(x), d):
        e = min(s + d, len(x))
        y[s:e] += g * y[s - d : e - d]
    return y


def _allpass(x, d, g):
    """y[n] = -g*x[n] + x[n-d] + g*y[n-d]"""
    y = -g * x
    y[d:] += x[:-d]
    for s in range(d, len(x), d):
        e = min(s + d, len(x))
        y[s:e] += g * y[s - d : e - d]
    return y


def echo(stereo, delay_s, feedback):
    d = int(delay_s * SR)
    return np.stack([_comb(stereo[:, c], d, feedback) for c in range(2)], axis=1)


def reverb(stereo, wet=0.35):
    """Schroeder 混响：6 个梳状滤波器加 2 个全通。湿声按干声 RMS 缩放。"""
    wet_sig = np.zeros_like(stereo)
    for ch in range(2):
        x = stereo[:, ch]
        acc = np.zeros_like(x)
        for d in (1557, 1617, 1491, 1422, 1277, 1356):
            acc += _comb(x, d + 23 * ch, 0.82)
        for d, g in ((225, 0.5), (556, 0.5)):
            acc = _allpass(acc, d, g)
        wet_sig[:, ch] = lowpass(acc, 5000)
    rms = lambda v: np.sqrt(np.mean(v ** 2)) + 1e-9
    wet_sig *= rms(stereo) / rms(wet_sig) * wet
    return stereo + wet_sig


def write_wav(path, data):
    pcm = (np.clip(data, -1, 1) * 32767).astype("<i2")
    channels = 1 if pcm.ndim == 1 else pcm.shape[1]
    with wave.open(path, "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def wav_to_ogg(wav_path, ogg_path):
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", wav_path,
         "-c:a", "libvorbis", "-q:a", "5", ogg_path],
        check=True,
    )
