"""Bake attack-band balance and sustain from the live Ogg samples for stage feedback."""

from array import array
import json
from concurrent.futures import ThreadPoolExecutor
from math import sqrt
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]
RATE = 8000


def envelope(samples):
    low = mid = total = bass = high = attack = tail = 0.0
    for index, value in enumerate(samples):
        low += (value - low) * .15
        mid += (value - mid) * .63
        energy = value * value
        if index < 1920:
            total += energy
            bass += low * low
            high += (value - mid) ** 2
        if index < 960:
            attack += energy
        elif index < 2880:
            tail += energy
    return [round(min(1, sqrt(bass / max(total, 1e-8))), 3),
            round(min(1, sqrt(high / max(total, 1e-8)) * 2.6), 3),
            round(min(1, sqrt(tail / max(attack * 2, 1e-8))), 3)]


def analyze(part):
    source = ROOT / f"audio/live/{part}.ogg"
    pcm = subprocess.check_output([
        "ffmpeg", "-v", "error", "-i", str(source), "-t", "0.36",
        "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-",
    ])
    samples = array("f")
    samples.frombytes(pcm)
    if sys.byteorder == "big":
        samples.byteswap()
    return part, envelope(samples)


def main():
    parts = json.loads((ROOT / "data/live_voices.json").read_text())
    with ThreadPoolExecutor(max_workers=6) as pool:
        profiles = dict(pool.map(analyze, sorted(parts)))
    lines = [f'  {json.dumps(part)}: {json.dumps(values)}' for part, values in profiles.items()]
    (ROOT / "data/live_timbre.json").write_text("{\n" + ",\n".join(lines) + "\n}\n")


if __name__ == "__main__":
    main()
