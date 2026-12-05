#!/usr/bin/env python3
"""Render the original eight stems to an aligned bed and three performance layers."""
import argparse
import json
import subprocess
import warnings
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from scipy import signal
from scipy.io import wavfile
from scipy.io.wavfile import WavFileWarning

ROOT = Path(__file__).resolve().parents[2]
SCORE = ROOT / "data/final_track.json"
GUIDE = ROOT / "data/final_track_guide.json"
OUT = ROOT / "audio/final_track"
TRACKS = ("人声", "鼓", "贝斯", "吉他", "钢琴", "持续音", "短促瞬态", "其余声音")
DEPTH = {"strike": 0.78, "phrase": 0.80, "span": 0.72, "relay": 0.66}


def write_ogg(path: Path, pcm: np.ndarray, sample_rate: int, quality: str) -> None:
    with subprocess.Popen(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
         "-f", "f32le", "-ar", str(sample_rate), "-ac", "2", "-i", "pipe:0",
         "-c:a", "libvorbis", "-q:a", quality, str(path)],
        stdin=subprocess.PIPE,
    ) as encoder:
        with encoder.stdin as sink:
            for start in range(0, len(pcm), sample_rate * 8):
                sink.write(pcm[start:start + sample_rate * 8].tobytes())
        if encoder.wait():
            raise RuntimeError(f"Could not encode {path}")


def settings(path: Path) -> None:
    """Playable streams seek on the song clock, so they must never loop."""
    if path.exists():
        return
    path.write_text("[remap]\n\nimporter=\"oggvorbisstr\"\ntype=\"AudioStreamOggVorbis\"\n\n"
                    "[params]\n\nloop=false\nloop_offset=0\nbpm=0\nbeat_count=0\nbar_beats=4\n")


def load_stems(directory: Path):
    paths = [directory / f"{index:02}.wav" for index in range(1, len(TRACKS) + 1)]
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", WavFileWarning)
        streams = [wavfile.read(path, mmap=True) for path in paths]
    sample_rate, first = streams[0]
    if any(rate != sample_rate or pcm.shape != first.shape or pcm.dtype != np.float32
           for rate, pcm in streams):
        raise ValueError("Expected eight equal-length stereo float WAVs at one sample rate")
    if first.ndim != 2 or first.shape[1] != 2:
        raise ValueError("Expected stereo WAVs")
    return sample_rate, [pcm for _, pcm in streams]


def extract_stems(archive: Path, directory: Path) -> None:
    with zipfile.ZipFile(archive) as source:
        files = {Path(info.filename).name: info for info in source.infolist()}
        for index, name in enumerate(TRACKS, start=1):
            label = f"{index:02} {name}.wav"
            with source.open(files[label]) as src, (directory / f"{index:02}.wav").open("wb") as out:
                while chunk := src.read(1024 * 1024):
                    out.write(chunk)


def write_track_guide(stems, rate: int, frames: int) -> None:
    """Record the attacks heard in each lane on the same timebase as the song."""
    hop = round(rate / 200)
    count = frames // hop
    rows = {}
    for role, sources, spacing, threshold in (
        ("drummer", (2,), 0.170, 0.21),
        ("bass", (3,), 0.215, 0.19),
        ("guitar", (4,), 0.215, 0.20),
        ("keys", (5, 6, 8), 0.325, 0.22),
    ):
        flux = np.zeros(count, dtype=np.float32)
        audible = np.zeros(count, dtype=np.float32)
        for source in sources:
            pcm = stems[source - 1][:count * hop].reshape(count, hop, 2)
            rms = np.sqrt(np.mean(pcm * pcm, axis=(1, 2)))
            envelope = np.log1p(220.0 * rms)
            attack = envelope[3:] - envelope[:-3]
            flux[3:] = np.maximum(flux[3:], attack)
            audible = np.maximum(audible, rms)
        peaks, _ = signal.find_peaks(flux, distance=round(spacing * rate / hop),
                                     prominence=threshold, height=threshold)
        peaks = peaks[audible[peaks] >= (0.008 if role == "drummer" else 0.005)]
        rows[role] = [round(max(0.0, (sample - 1) * hop / rate), 3) for sample in peaks]
        print(f"{role:8} {len(rows[role]):4} guide attacks", flush=True)
    GUIDE.write_text("{\n" + ",\n".join(
        f"  {json.dumps(role)}: {json.dumps(notes, separators=(',', ':'))}"
        for role, notes in rows.items()) + "\n}\n")


def render(directory: Path) -> None:
    chart = json.loads(SCORE.read_text())
    rate, stems = load_stems(directory)
    frames = round(chart["length"] * rate)
    if frames > len(stems[0]):
        raise ValueError("The score extends beyond the source takes")
    write_track_guide(stems, rate, frames)
    shape = (frames, 2)
    bed = np.zeros(shape, dtype=np.float32)
    for stem in stems:
        bed += stem[:frames]
    gain = min(1.0, 0.91 / float(np.max(np.abs(bed))))
    bed *= gain
    natural = np.zeros(shape, dtype=np.float32)
    soft = np.zeros(shape, dtype=np.float32)
    partner = np.zeros(shape, dtype=np.float32)

    for cue in chart["cues"]:
        at = round(cue["at"] * rate)
        stop = round((cue["at"] + cue["dur"]) * rate)
        if not 0 <= at < stop <= frames:
            raise ValueError(f"Invalid audio range in {cue}")
        count = stop - at
        envelope = np.ones(count, dtype=np.float32)
        rise = round(0.006 * rate)
        fall = min(round(0.075 * rate), count // 4)
        envelope[:rise] = np.sin(np.linspace(0, np.pi / 2, rise)) ** 2
        envelope[-fall:] = np.cos(np.linspace(0, np.pi / 2, fall)) ** 2
        mask = envelope[:, None] * (gain * DEPTH[cue["kind"]])
        source = stems[cue["stem"] - 1][at:stop] * mask
        if np.sqrt(np.mean(source ** 2)) < 0.001:
            print(f"Quiet source at {cue['at']:.3f}: {cue['label']}")
        bed[at:stop] -= source
        natural[at:stop] += source
        cutoff = 700 if cue["stem"] == 3 else 1100
        filtered = signal.sosfilt(signal.butter(1, cutoff, fs=rate, output="sos"), source, axis=0)
        soft[at:stop] += (source * 0.22 + filtered * 0.78) * 0.82
        if "partner" in cue:
            reply = stems[cue["partner"] - 1][at:stop] * mask
            bed[at:stop] -= reply
            partner[at:stop] += reply

    # Preserve the recorded decay, then de-click the last fraction of a second.
    fall = int(rate * 0.22)
    bed[-fall:] *= np.linspace(1.0, 0.0, fall)[:, None]
    OUT.mkdir(parents=True, exist_ok=True)
    for name, pcm, quality in (("bed", bed, "4"), ("natural", natural, "4"),
                               ("soft", soft, "3"), ("partner", partner, "3")):
        path = OUT / f"{name}.ogg"
        write_ogg(path, pcm, rate, quality)
        settings(path.with_suffix(".ogg.import"))
        print(f"{name:8} {path.stat().st_size:9,d} bytes", flush=True)
    print(f"{len(chart['cues'])} cues | {frames / rate:.3f} s | master gain {gain:.3f}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Final stems ZIP or an extracted directory containing 01.wav–08.wav")
    args = parser.parse_args()
    if args.source.is_dir():
        render(args.source)
        return
    with TemporaryDirectory(prefix="kaliope-final-stems-") as temporary:
        directory = Path(temporary)
        extract_stems(args.source, directory)
        render(directory)


if __name__ == "__main__":
    main()
