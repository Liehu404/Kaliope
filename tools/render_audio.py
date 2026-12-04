"""渲染全部音频：铺底 bed.ogg 和 samples/ 下的采样，并写 data/samples.json。
用法：python3.14 tools/render_audio.py [bed|samples|all]"""
import json
import os
import subprocess
import sys

import numpy as np

import theory as T
import voices_drum as D
import voices_fx as FX
import voices_loop as L
import voices_pitch as P
from synth import SR, peak_normalize, wav_to_ogg, write_wav

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
AUDIO = os.path.join(ROOT, "audio")
SAMPLES = os.path.join(AUDIO, "samples")
TARGET = 0.708          # 约 -3 dBFS
MANIFEST = {}


def _ensure():
    os.makedirs(SAMPLES, exist_ok=True)


def _decoded_peak(path):
    r = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-ac", "1", "-ar", "44100", "-"],
                       capture_output=True, check=True)
    return float(np.max(np.abs(np.frombuffer(r.stdout, "<f4"))))


def save_ogg(name, x, pitched=False, midi=None):
    """编码后解码测峰值：Vorbis 在尖锐瞬态上会过冲，超过 0.9 就降增益重编。"""
    wav = os.path.join(SAMPLES, name + ".wav.tmp")
    ogg = os.path.join(SAMPLES, name + ".ogg")
    gain = TARGET
    for _ in range(4):
        write_wav(wav, peak_normalize(x, gain))
        wav_to_ogg(wav, ogg)
        p = _decoded_peak(ogg)
        if p <= 0.9:
            break
        gain *= 0.85 / p
    os.remove(wav)
    MANIFEST[name + ".ogg"] = {"loop": False, "pitched": pitched, "midi": midi}


def save_loop(name, x, pitched=False, midi=None):
    write_wav(os.path.join(SAMPLES, name + ".wav"), peak_normalize(x, TARGET))
    MANIFEST[name + ".wav"] = {"loop": True, "pitched": pitched, "midi": midi}


def needed_midis():
    """每种乐器需要的最终音高：所有和弦的 8 级音阶梯加该乐器的八度偏移。"""
    out = {}
    for inst, oct_ in T.OCT.items():
        s = set()
        for c in T.CHORDS:
            for m in T.ladder(c):
                s.add(m + oct_)
        out[inst] = sorted(s)
    return out


def render_fx():
    for name, fn in (("drum_kick", D.kick), ("drum_snare", D.snare), ("drum_tom", lambda: D.tom(110)),
                     ("drum_crash", D.crash), ("drum_hat", D.hat), ("clap", D.clap), ("shaker", D.shaker),
                     ("boom", D.boom), ("riser", D.riser), ("whoosh", D.whoosh), ("cheer", D.cheer),
                     ("tick_lo", lambda: D.tick(False)), ("tick_hi", lambda: D.tick(True)),
                     ("shine", FX.shine), ("swell", FX.swell), ("ping", FX.ping)):
        save_ogg(name, fn())
    print("fx done")


def render_pitched():
    need = needed_midis()
    for name, fn, inst in (("harp", P.pluck, "harp"), ("marimba", P.marimba, "marimba"),
                           ("bass", P.bass, "bass"), ("bell", P.bell, "bell"), ("lead", P.lead, "lead")):
        for m in need[inst]:
            save_ogg(f"{name}_{m}", fn(m), True, m)
    print("pitched done", {k: len(v) for k, v in need.items()})


def render_loops():
    for c in T.CHORDS:
        save_loop(f"acc_{c}", L.accordion_chord(T.triad(c), 2.0), True, T.triad(c)[0])
    need = needed_midis()
    for m in need["bow"]:
        save_loop(f"bow_{m}", L.bow(m, 1.0), True, m)
    for m in need["wind"]:
        save_loop(f"wind_{m}", L.wind(m, 1.0), True, m)
    save_loop("air", L.bellows_air(1.0))
    print("loops done")


def render_bed_file():
    import bed
    buf = bed.render_bed()
    wav = os.path.join(AUDIO, "bed.wav.tmp")
    write_wav(wav, buf)
    wav_to_ogg(wav, os.path.join(AUDIO, "bed.ogg"))
    os.remove(wav)
    rms = 20 * np.log10(np.sqrt(np.mean(buf ** 2)))
    print("bed", round(len(buf) / SR, 2), "s  peak", round(float(np.max(np.abs(buf))), 3), "rms dB", round(float(rms), 1))


def main():
    what = sys.argv[1] if len(sys.argv) > 1 else "all"
    _ensure()
    if what in ("samples", "all"):
        render_fx()
        render_pitched()
        render_loops()
        os.makedirs(os.path.join(ROOT, "data"), exist_ok=True)
        with open(os.path.join(ROOT, "data", "samples.json"), "w", encoding="utf-8") as f:
            json.dump(MANIFEST, f, ensure_ascii=False, indent=1, sort_keys=True)
        print("samples", len(MANIFEST))
    if what in ("bed", "all"):
        render_bed_file()


if __name__ == "__main__":
    main()
