#!/usr/bin/env python3
"""Author playable time cells from eight recorded stems and render an independent bed."""
import argparse
from collections.abc import Iterator
import json
import subprocess
import warnings
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from scipy import ndimage, signal
from scipy.io import wavfile
from scipy.io.wavfile import WavFileWarning

ROOT = Path(__file__).resolve().parents[2]
SCORE = ROOT / "data/final_track.json"
TAGS = ROOT / "data/final_track_tags.json"
OUT = ROOT / "audio/final_track"
TRACKS = (
    # Sound labels, visibility floor, minimum gap, longest intact musical cell.
    ("人声", 0.006, 0.26, 1.08),
    ("鼓", 0.009, 0.155, 0.54),
    ("贝斯", 0.006, 0.20, 0.87),
    ("吉他", 0.0035, 0.22, 0.88),
    ("钢琴", 0.0018, 0.25, 1.02),
    ("持续音", 0.004, 0.31, 1.27),
    ("短促瞬态", 0.0019, 0.19, 0.54),
    ("其余声音", 0.0036, 0.26, 1.10),
)


def write_ogg(path: Path, pcm: np.ndarray, sample_rate: int) -> None:
    with subprocess.Popen(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y",
         "-f", "f32le", "-ar", str(sample_rate), "-ac", "2", "-i", "pipe:0",
         "-c:a", "libvorbis", "-q:a", "4", str(path)],
        stdin=subprocess.PIPE,
    ) as encoder:
        with encoder.stdin as sink:
            for start in range(0, len(pcm), sample_rate * 8):
                sink.write(pcm[start:start + sample_rate * 8].tobytes())
        if encoder.wait():
            raise RuntimeError(f"Could not encode {path}")


def load_stems(directory: Path):
    paths = [directory / f"{index:02}.wav" for index in range(1, len(TRACKS) + 1)]
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", WavFileWarning)
        streams = [wavfile.read(path, mmap=True) for path in paths]
    sample_rate, first = streams[0]
    if first.ndim != 2 or first.shape[1] != 2:
        raise ValueError("Expected stereo WAVs")
    if any(rate != sample_rate or pcm.shape != first.shape or pcm.dtype != np.float32
           for rate, pcm in streams):
        raise ValueError("Expected eight equal-length float WAVs at one sample rate")
    return sample_rate, [pcm for _, pcm in streams]


def extract_stems(archive: Path, directory: Path) -> None:
    with zipfile.ZipFile(archive) as source:
        files = {Path(info.filename).name: info for info in source.infolist()}
        for index, (name, *_) in enumerate(TRACKS, start=1):
            with source.open(files[f"{index:02} {name}.wav"]) as src:
                with (directory / f"{index:02}.wav").open("wb") as out:
                    while chunk := src.read(1024 * 1024):
                        out.write(chunk)


def sound_regions(audible: np.ndarray) -> Iterator[tuple[int, int]]:
    edges = np.flatnonzero(np.diff(np.r_[False, audible, False]))
    yield from zip(edges[::2], edges[1::2])


def make_tags(pcm: np.ndarray, rate: int, threshold: float,
              separation: float, longest: float) -> list[tuple[float, float]]:
    hop = round(rate / 200)
    step = hop / rate
    blocks = pcm[:len(pcm) // hop * hop].reshape(-1, hop, 2)
    rms = np.sqrt(np.mean(blocks * blocks, axis=(1, 2)))
    smooth = ndimage.uniform_filter1d(rms, size=5)
    audible = ndimage.binary_closing(smooth > threshold, structure=np.ones(17, dtype=bool))
    flux = np.log1p(smooth * 230)
    rising = np.r_[np.zeros(3), flux[3:] - flux[:-3]]
    peaks, _ = signal.find_peaks(rising, distance=round(separation / step),
                                 height=0.14, prominence=0.11)
    times = []
    floor_frames = round(separation / step)
    cap = round(longest / step)
    for start, end in sound_regions(audible):
        if end - start < round(0.09 / step):
            continue
        lo, hi = np.searchsorted(peaks, (start + floor_frames, end - round(0.07 / step)))
        points = [start]
        for peak in peaks[lo:hi]:
            attack = peak - 2
            if attack - points[-1] >= floor_frames:
                points.append(attack)
        expanded = [points[0]]
        for boundary in [*points[1:], end]:
            gap = boundary - expanded[-1]
            if gap > cap:
                # Keep genuinely continuous singing and sustained instruments playable
                # through the entire region without making staccato tags.
                pieces = int(np.ceil(gap / cap))
                expanded.extend(round(x) for x in np.linspace(expanded[-1], boundary, pieces + 1)[1:-1])
            expanded.append(boundary)
        for first, last in zip(expanded, expanded[1:]):
            if (last - first) * step < 0.075:
                continue
            times.append((round(first * step, 4), round(last * step, 4)))
    return times


def synth_bed(stems, frames: int, rate: int, score: dict) -> np.ndarray:
    """A quiet pitched pulse inferred from the harmony. No recorded samples enter this bed."""
    bar = 4.0 * 60 / score["bpm"]
    seconds = len(stems[0]) / rate
    bass_reference, pad_reference = stems[2], stems[5]
    points = np.linspace(0.0, 1.0, int(rate * 1.2), endpoint=False)
    analysis_times = points * 1.2
    query = np.rint(analysis_times * rate).astype(int)[::16]
    pitches = 440.0 * 2.0 ** ((np.arange(28, 49) - 69) / 12)
    harmonics = np.arange(1, 4)
    analyze = np.exp(-2j * np.pi * (pitches[:, None] * harmonics).flatten()[:, None] * query / rate)
    analyze *= np.hanning(len(query))

    source = np.zeros(frames, dtype=np.float32)
    last_note = 55.0
    for start in np.arange(score["beat_zero"] - bar, seconds, bar):
        a = max(0, round(start * rate))
        if a + query[-1] >= len(bass_reference):
            break
        samples = (bass_reference[a + query].mean(axis=1) + pad_reference[a + query].mean(axis=1) * 0.85)
        energies = np.abs(analyze @ samples).reshape(len(pitches), 3)
        weights = energies @ np.array([1.0, 0.42, 0.21])
        if weights.max() > 0.25:
            last_note = float(pitches[weights.argmax()])
        b = min(frames, round((start + bar + 0.10) * rate))
        if b <= a:
            continue
        t = np.arange(b - a) / rate
        env = np.minimum(np.minimum(t / 0.108, ((b - a) / rate - t) / 0.113), 1.0)
        source[a:b] += env * (np.sin(2 * np.pi * last_note * t) * 0.022 +
                              np.sin(2 * np.pi * last_note * 1.5 * t) * 0.009)
    beat = 60 / score["bpm"]
    t = np.arange(round(rate * 0.112)) / rate
    hit = np.sin(2.0 * np.pi * (65.0 * t - 71.0 * t * t)) * np.exp(-t * 34) * np.minimum(t / 0.006, 1.0)
    for n, start in enumerate(np.arange(score["beat_zero"], frames / rate - 0.2, beat)):
        a = round(start * rate)
        source[a:a + len(t)] += hit * (0.019 if n % 4 == 0 else 0.013)
    fade = round(rate * 1.25)
    source[-fade:] *= np.linspace(1.0, 0.0, fade)
    return np.repeat(source[:, None], 2, axis=1)


def render(directory: Path) -> None:
    score = json.loads(SCORE.read_text())
    rate, stems = load_stems(directory)
    frames = round(score["length"] * rate)
    if frames > len(stems[0]):
        raise ValueError("The score extends past the source takes")
    OUT.mkdir(parents=True, exist_ok=True)

    bed = synth_bed(stems, frames, rate, score)
    write_ogg(OUT / "bed.ogg", bed, rate)
    arrangement = []
    for lane, (name, floor, gap, longest) in enumerate(TRACKS):
        pcm = stems[lane][:frames]
        marks = make_tags(pcm, rate, floor, gap, longest)
        arrangement.append({"label": name, "tags": marks})
        for parity in range(2):
            layer = np.zeros((frames, 2), dtype=np.float32)
            for at, end in marks[parity::2]:
                first = round(at * rate)
                last = round(end * rate)
                envelope = np.ones(last - first, dtype=np.float32)
                fade = min(round(rate * 0.008), len(envelope) // 4)
                window = np.sin(np.linspace(0.0, np.pi * 0.5, fade)) ** 2
                envelope[:fade] = window
                envelope[-fade:] = window[::-1]
                layer[first:last] = pcm[first:last] * envelope[:, None] * 0.86
            write_ogg(OUT / f"lane_{lane + 1}_{parity}.ogg", layer, rate)
        print(f"{name}: {len(marks)} tags", flush=True)
    TAGS.write_text('{"lanes":[\n' + ',\n'.join(
        "  " + json.dumps(row, ensure_ascii=False, separators=(",", ":"))
        for row in arrangement) + '\n]}\n')
    print(f"{sum(len(row['tags']) for row in arrangement)} playable tags", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="The final stems ZIP or a directory with 01.wav–08.wav")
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
