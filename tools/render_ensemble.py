"""Render independently controllable phrase groups from their authored events.

Both ends of a group have the same pitches, duration and attacks. A short silent
prefix lets Godot start the group before the downbeat and seek to the score clock.
"""
import json
import tempfile
from pathlib import Path

import numpy as np
from scipy.signal import butter, sosfilt

from render_phrases import BEAT, PROJECT, sample, voice
from synth import SR, highpass, lowpass, wav_to_ogg, write_wav
from voices_loop import accordion, bow, wind

PADDING = .18
SCORE = json.loads((PROJECT / "data/ensemble_score.json").read_text())


def note_layers(source, pitch, frames):
    seconds = frames / SR
    t = np.arange(frames) / SR
    if source in ("reed", "bow", "wind"):
        synth = {"reed": accordion, "bow": bow, "wind": wind}[source]
        raw = np.resize(synth(pitch), frames)
        raw = raw / max(.1, np.max(np.abs(raw)))
        noise = np.random.default_rng(pitch).standard_normal(frames)
        noise = sosfilt(butter(2, [1600, 5800], fs=SR, btype="band", output="sos"), noise)
        warm = lowpass(raw, 1100, 2) * .88
        bright = raw + (.43 if source == "wind" else .11) * noise
        ramp = np.minimum(1, t / (.045 if source == "bow" else .022))
    else:
        if source == "guitar":
            ref = min(range(48, 85, 6), key=lambda v: abs(v-pitch))
            string = sample(f"guitar/pick_{ref}.ogg")
            raw = np.interp(np.arange(frames)*2**((pitch-ref)/12), np.arange(len(string)), string, right=0)
        elif source == "keys":
            raw = voice(source, pitch, seconds)[:frames]
        elif source in ("harp", "bass", "dead", "marimba"):
            name = "bass" if source == "dead" else source
            paths = (PROJECT / "audio/samples").glob(f"{name}_*.ogg")
            ref = min((int(p.stem.split("_")[-1]) for p in paths), key=lambda v: abs(v-pitch))
            src = sample(f"samples/{name}_{ref}.ogg")
            raw = np.interp(np.arange(frames)*2**((pitch-ref)/12), np.arange(len(src)), src, right=0)
            if source == "dead":
                raw = highpass(raw, 320) * np.exp(-t/.026) + .23 * np.exp(-t/.012)*np.sin(2*np.pi*130*t)
        else:
            src = sample("samples/shaker.ogg" if source == "shaker" else f"samples/drum_{source}.ogg")
            raw = np.interp(np.arange(frames)*2**(pitch/12), np.arange(len(src)), src, right=0)
        raw = raw / max(.12, np.max(np.abs(raw)))
        warm = lowpass(raw, 1350 if source != "shaker" else 3300, 2)
        bright = raw + .18 * highpass(raw, 2400)
        ramp = np.minimum(1, t/.0015)
    fade = np.minimum(1, (frames-np.arange(frames))/min(frames, round(.025*SR)))
    return np.array([warm, bright]) * ramp * fade


def render():
    out = PROJECT / "audio/ensemble"
    out.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for phrase_id, phrase in SCORE["phrases"].items():
            for index, group in enumerate(phrase["groups"]):
                notes = group["notes"]
                first = notes[0][0]
                end = max(n[0]+n[2] for n in notes)
                layers = np.zeros((2, round((PADDING+(end-first)*BEAT)*SR)+2))
                for at, pitch, duration, velocity in notes:
                    pos = round((PADDING+(at-first)*BEAT)*SR)
                    frames = round(duration*BEAT*SR)
                    sound = note_layers(group["sound"], pitch, frames)
                    layers[:, pos:pos+frames] += velocity*sound
                # One gain per pair preserves the physical level difference.
                scale = .72 / max(1, np.max(np.abs(layers)))
                for postfix, layer in zip(("soft", "open"), layers):
                    name = f"{phrase_id}_{index}_{postfix}"
                    wav = Path(tmp) / (name+".wav")
                    write_wav(str(wav), scale*layer)
                    wav_to_ogg(wav, out / (name+".ogg"))


if __name__ == "__main__":
    render()
