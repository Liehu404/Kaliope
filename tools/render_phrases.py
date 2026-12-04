"""Print the interactive band's stereo phrases and their animation cues from song.json."""
import json
import subprocess
import tempfile
from functools import cache
from pathlib import Path

import numpy as np
from scipy.signal import butter, sosfilt

from synth import SR, midi_hz, place, reverb, wav_to_ogg, write_wav

PROJECT = Path(__file__).resolve().parents[1]
SONG = json.loads((PROJECT / 'data/song.json').read_text())
OUT = PROJECT / 'audio/phrases'
BEAT = 60 / SONG['bpm']

# Each row is a two-bar call and answer followed by its continuation and cadence.
# The vertical stroke divides the two beats when a section asks for a second cue.
LINES = {
    'intro': ('e4 a4 c5 | b4 a4 e4', 'f4 a4 c5 | d5 c5 a4',
              'g4 e4 g4 | b4 c5 e5', 'd5 b4 a4 | g4 d4 e4'),
    'verse': ('a4 c5 b4 | a4 e4 g4', 'a4 g4 f4 | e4 f4 a4',
              'g4 c5 e5 | d5 c5 g4', 'b4 d5 b4 | a4 g4 e4'),
    'pre': ('a4 c5 d5 | c5 a4 c5', 'b4 d5 e5 | d5 b4 d5',
            'c5 e5 g5 | e5 d5 c5', 'e5 d5 c5 | b4 a4 g4'),
    'hook': ('c5 c5 a4 | g4 a4 c5', 'e5 d5 c5 | g4 c5 e5',
             'd5 d5 b4 | a4 b4 d5', 'e5 g5 e5 | c5 b4 a4'),
    'bridge': ('f4 a4 e5 | d5 c5 a4', 'e4 a4 c5 | b4 a4 e4',
               'f4 c5 a4 | g4 a4 c5', 'b4 a4 g4 | d4 g4 b4'),
    'solo': ('a4 c5 e5 | g5 e5 c5', 'c5 a4 g4 | a4 c5 f5',
             'e5 g5 c6 | b5 g5 e5', 'd5 g5 d5 | b4 a4 g4'),
    'outro': ('c5 a4 f4 | g4 a4 c5', 'b4 d5 a4 | g4 d4 g4',
              'e5 c5 a4 | b4 c5 e5', 'e5 c5 b4 | a4 e4 a4'),
}
FORMS = {'verse1': 'verse', 'verse2': 'verse', 'chorus1': 'hook', 'final': 'hook'}
ROOT = {'Am': 45, 'F': 41, 'C': 48, 'G': 43, 'Dm': 50}
SCALE = [m for m in range(36, 98) if m % 12 in (0, 2, 4, 5, 7, 9, 11)]


def midi(name):
    return 12 * (int(name[-1]) + 1) + dict(c=0, d=2, e=4, f=5, g=7, a=9, b=11)[name[0]]


@cache
def sample(path):
    raw = subprocess.check_output(['ffmpeg', '-v', 'error', '-i', str(PROJECT / 'audio' / path),
                                   '-f', 'f32le', '-ac', '1', '-ar', str(SR), '-'])
    return np.frombuffer(raw, '<f4')


@cache
def voice(role, pitch, length):
    t = np.arange(round((length + .14) * SR)) / SR
    if role == 'guitar':
        reference = min(range(48, 85, 6), key=lambda n: abs(n - pitch))
        string = sample(f'guitar/pick_{reference}.ogg')
        # Slow vibrato enters after the pick; a gently driven cabinet rounds the attack.
        ratio = 2 ** ((pitch - reference + .085 * np.sin(2*np.pi*5.4*t)
                       * np.clip((t-.10)/.23, 0, 1)) / 12)
        x = np.interp(np.cumsum(ratio)-ratio[0], np.arange(len(string)), string, right=0.)
        x = sosfilt(butter(2, [125, 4900], fs=SR, btype='bandpass', output='sos'), np.tanh(x*2.25))
    else:
        phase = 2*np.pi*midi_hz(pitch)*t
        # Rhodes tine and pickup, a softer attack than the picked foreground.
        x = np.sin(phase + 1.5*np.exp(-9*t)*np.sin(2*phase))
        x += .23*np.sin(2.003*phase)*np.exp(-3.8*t)
        x *= (1-np.exp(-t/.007))*np.exp(-1.9*t)
    return x * np.exp(-np.maximum(t-length, 0) / .033)


def finish(stereo):
    # Shared short room and asymmetric, filtered eighth-note repeat. Preserve the
    # quiet pickups and the level relationship between the answer and foreground.
    shade = sosfilt(butter(2, [250, 3000], btype='bandpass', fs=SR, output='sos'), stereo, axis=0)
    for ch, offset, amount in [(0, .50, .16), (1, .75, .20)]:
        n = round(offset*BEAT*SR)
        stereo[n:, ch] += shade[:-n, 1-ch] * amount
    stereo = reverb(stereo, .19)
    stereo[-int(.13*SR):] *= np.linspace(1, 0, int(.13*SR))[:, None]
    return .8 * np.tanh(stereo*1.25)


# Each pair gives the pickups in the front and back halves of a bar. Bridge
# phrases leave air; the hook anticipates its last note; solo replies run tighter.
RHYTHMS = {
    'intro': ((.56, 1.22), (.78, 1.23)), 'verse': ((.74, 1.25), (.46, 1.52)),
    'pre': ((.50, 1.50), (.76, 1.25)), 'hook': ((.76, 1.05), (.51, 1.49)),
    'bridge': ((.99, 1.51), (.76, 1.50)), 'solo': ((.38, .77), (.51, 1.03)),
    'outro': ((.78, 1.54), (.47, 1.03)),
}


def render(asset, pitches, chord, span, part, half, focus, section, drums, bass, double):
    tracks = {}
    # A short phrase has a shaped pickup, a passing tone and a sustained arrival.
    first = (part + half) % 2
    starts = [0., *RHYTHMS[section][first]]
    if span == 4:
        starts += [2., *(2.+beat for beat in RHYTHMS[section][1-first])]
    peaks = [.92, .69, .83, .91, .65, .86]
    backing = 'guitar' if focus == 'keys' else 'keys'
    for variant in (['line', 'answer', 'turn'] if double else ['line']):
        origin = 0. if variant == 'line' else 1.
        buf = np.zeros((round(((span-origin)*BEAT+1.10)*SR), 2))
        moves = []

        def add(role, at, pitch, length, gain, pan):
            place(buf, voice(role, pitch, round(length*BEAT, 3)), (at-origin)*BEAT, gain, pan)
            moves.append([round(at-origin, 3), role, min(3, max(0, (pitch-60)//4)), round(min(1, gain*2.9), 2)])

        if variant == 'line':
            for i, (at, pitch) in enumerate(zip(starts, pitches)):
                gap = (starts[i+1] if i+1 < len(starts) else span-.07) - at
                gate = .96 if i%3==2 or section=='bridge' else (.59 if section=='hook' and i%3==1 else .76)
                add(focus, at, pitch, gap*gate, .48*peaks[i], -.16 if focus=='guitar' else .13)
            # Play the chart's bass attacks and kit lightly under the melody.
            for at, pitch in bass:
                place(buf, sample(f'samples/bass_{pitch}.ogg'), at*BEAT, .25, -.04)
                moves.append([at, 'bass', pitch%4, .65])
            for at, pad in drums:
                name = ['hat', 'tom', 'snare', 'kick'][pad]
                place(buf, sample(f'samples/drum_{name}.ogg'), at*BEAT, .21 if pad==3 else .145, [-.23,.23,.09,0][pad])
                moves.append([at, 'drummer', pad, .77 if pad==3 else .58])
            # Off-centre electric-piano / guitar voicings glue the lead to the same room.
            root = ROOT[chord]+12
            third = root + (3 if chord.endswith('m') else 4)
            for pitch, pan in [(third, .43), (root+7, .26)]:
                add(backing, .03, pitch, .91, .10, pan)
            if section in ('hook','solo') and pitches[-1] >= 67:
                harmony = SCALE[SCALE.index(pitches[-1])-2]
                add(backing, starts[-1]+.018, harmony, .52, .145, .27)
        else:
            # All responses enter one beat into the same printed phrase. The fast
            # turn has two extra sixteenths leading to the same consonant landing.
            target = pitches[-1] if span == 2 else pitches[3]
            ix = SCALE.index(target)
            rhythm = [(1., -2), (1.52, 0)] if variant == 'answer' else [(1.,-2),(1.25,-1),(1.50,1),(1.75,0)]
            for j, (at, degree) in enumerate(rhythm):
                add(backing, at, SCALE[ix+degree], .31 if j==len(rhythm)-1 else .20,
                    .29 if variant=='turn' else .22, .34)
            if span == 4:
                add(backing, 3.26, SCALE[SCALE.index(pitches[-1])-2], .55, .17, .30)
        with tempfile.TemporaryDirectory() as tmp:
            wav = Path(tmp)/'mix.wav'
            write_wav(str(wav), finish(buf))
            wav_to_ogg(wav, OUT/f'{asset}_{variant}.ogg')
        tracks[variant] = sorted(moves, key=lambda e: e[0])
    return tracks


def build():
    OUT.mkdir(exist_ok=True)
    cues, clips, rendered = [], {}, {}
    for sec in SONG['sections']:
        section = FORMS.get(sec['key'], sec['key'])
        focus = 'keys' if sec['key'] in ('verse2','bridge') else 'guitar'
        for local_bar in range(sec['bars']):
            bar = sec['start']+local_bar
            events = [e for e in SONG['events'] if e['bar']==bar]
            dense = section in ('hook','solo') or (section in ('verse','pre') and local_bar%4==3)
            anchors = {round(e['beat']-(bar-1)*4, 3) for e in events if e['slot'] in ('bass','drums')}
            split = dense and 2. in anchors
            for start in ([0., 2.] if split else [0.]):
                assert start in anchors
                span = 2 if split else 4
                part = local_bar%4
                chord = SONG['chords'][bar-1]
                halves = LINES[section][part].split('|')
                notes = halves[int(start/2)] if split else ' '.join(halves)
                pitches = tuple(midi(n) for n in notes.split())
                double = (local_bar%4==2 or (local_bar%4==3 and start==2)) and section!='outro'
                drum, bass = [], []
                for e in events:
                    at = round(e['beat']-((bar-1)*4+start), 3)
                    if 0 <= at < span:
                        if e['slot']=='drums':
                            drum.append((at, e['pad']))
                        elif e['slot']=='bass':
                            bass.append((at, e['note']))
                signature = (section, focus, pitches, chord, span, part, int(start/2), tuple(drum), tuple(bass), double)
                if signature not in rendered:
                    asset = f'{section}_{len(rendered)+1:02d}'
                    clips[asset] = render(asset,pitches,chord,span,part,int(start/2),focus,section,drum,bass,double)
                    rendered[signature] = asset
                cues.append({'beat': (bar-1)*4+start, 'clip': rendered[signature], 'double': double})
    output = {'bpm': SONG['bpm'], 'clips': clips, 'cues': cues}
    (PROJECT/'data/phrase_score.json').write_text(json.dumps(output, separators=(',',':'))+'\n')
    print(f'{len(cues)} cues, {len(clips)} arrangements, {sum(map(len, clips.values()))} stereo clips')


if __name__ == '__main__':
    build()
