"""Render phase-aligned fill layers. The cymbal has its own controllable tail."""
import json
import tempfile
from pathlib import Path

import numpy as np
from scipy.signal import butter, sosfilt

from render_phrases import PROJECT, SONG, sample
from synth import SR, wav_to_ogg, write_wav


def render():
    cue = json.loads((PROJECT / "data/drum_rehearsal.json").read_text())
    beat_seconds = 60 / SONG["bpm"]
    lead = cue["audio_lead_beats"]
    frames = round((lead + cue["end_beat"] - cue["start_beat"]) * beat_seconds * SR)
    layers = {name: np.zeros(frames) for name in ("round", "bright", "cymbal")}
    for event in cue["events"]:
        path = cue["sources"][event["source"]].removeprefix("res://audio/")
        src = sample(path)
        ratio = 2 ** (event["semitones"] / 12)
        tone = np.interp(np.arange(0, len(src), ratio), np.arange(len(src)), src)
        start = round((lead + event["at"]) * beat_seconds * SR)
        tone = tone[:frames - start] * event["velocity"]
        window = slice(start, start + len(tone))
        if event["id"] == cue["control"]["target"]:
            layers["cymbal"][window] += tone
        else:
            layers["round"][window] += sosfilt(butter(2, 1700, fs=SR, output="sos"), tone)
            layers["bright"][window] += tone

    output = PROJECT / "audio/rehearsal"
    output.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for name, layer in layers.items():
            fade = round(cue["control"]["release_ms"] * SR / 1000)
            layer[-fade:] *= np.linspace(1, 0, fade)
            wav = Path(tmp) / (name + ".wav")
            write_wav(str(wav), layer)
            wav_to_ogg(wav, output / (name + ".ogg"))


if __name__ == "__main__":
    render()
