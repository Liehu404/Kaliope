"""Merge the original eight written parts with guitar and electric piano on one timeline."""
import json
from render_phrases import PROJECT, SONG, FORMS, ROOT

TRACKS = [
    ('guitar', '电吉他', '54D0EC'), ('keys', '电钢琴', 'FFB1E9'),
    ('bass', '贝斯', 'B7A8FF'), ('drums', '架子鼓', 'FAC374'),
    ('harp', '竖琴', '9BD6FF'), ('chords', '手风琴', 'D7A8F3'),
    ('wind', '管乐', 'FB9EB8'), ('marimba', '木琴', 'FFBAB2'),
    ('bow', '弓弦', '9DBDFE'), ('shaker', '沙锤', 'F9A878'),
]


def native_part(track, event, chord):
    if track == 'drums':
        return 'kit_'+['crash','tom','snare','kick'][event['pad']]
    if track == 'chords':
        return 'acc_'+chord
    if track == 'harp':
        if event['type']=='sweep':
            return f"harp_{chord}_{'up' if event['dir']>0 else 'down'}"
        return f"harp_{chord}_{event['string']}"
    if track == 'shaker':
        return 'shaker_pickup'
    return f"{track}_note_{event['note']}"


def free_parts(track):
    defaults = {}
    for chord,root in ROOT.items():
        if track in ('guitar','keys'):
            part = f'{track}_chord_{chord}'
        elif track in ('bass','marimba','wind','bow'):
            note = root+{'bass':-12,'marimba':24,'wind':24,'bow':12}[track]
            part = f'{track}_note_{note}'
        else:
            part = {'drums':'kit_snare','harp':f'harp_{chord}_up','chords':f'acc_{chord}','shaker':'shaker_pickup'}[track]
        defaults[chord] = part
    return defaults


def build():
    arrangement = json.loads((PROJECT/'data/live_arrangement.json').read_text())
    notes = {track:{} for track,_,_ in TRACKS}
    for event in SONG['events']:
        track = 'marimba' if event['slot']=='keys' else event['slot']
        chord = SONG['chords'][event['bar']-1]
        duration = event.get('dur',event.get('len',1.25 if track=='chords' else .45))
        notes[track][event['beat']] = {'beat':event['beat'],'part':native_part(track,event,chord),'length':duration}
    # The opening is a band call-and-response. Even the later orchestral
    # parts get a playable entrance here before the verse thins out.
    for track, pickups in arrangement['intro_parts'].items():
        defaults = free_parts(track)
        for beat,length in pickups:
            chord = SONG['chords'][int(beat//4)]
            notes[track].setdefault(beat,{'beat':beat,'length':length,'part':defaults[chord]})
    guide = []
    for section in SONG['sections']:
        key = section['key']
        patterns = arrangement['sections'][key]
        for i in range(section['bars']):
            bar = section['start']+i
            chord = SONG['chords'][bar-1]
            for offset,*parts in arrangement['patterns'][patterns[i%len(patterns)]]:
                beat = (bar-1)*4+offset
                for j,part in enumerate(parts):
                    track = part.split('_')[0]
                    if part.endswith('_line'):
                        sound = f'{track}_{FORMS.get(key,key)}_{i%4}_{int(offset>=2)}'
                    else:
                        sound = part if part=='drums_fill' else part+'_'+chord
                    row = notes[track].setdefault(beat,{'beat':beat,'part':sound,
                                            'length':min(4-offset,1.45 if part.endswith('_chord') else 1.65)})
                    if j==0:
                        row['guide'] = True
                        guide.append([beat,track])
    tracks = []
    for track, label, color in TRACKS:
        events = sorted(notes[track].values(),key=lambda event:event['beat'])
        for earlier,later in zip(events,events[1:]):
            earlier['length'] = min(earlier['length'],later['beat']-earlier['beat'])
        tracks.append({'id':track,'label':label,'color':color,'free':free_parts(track),'events':events})
    return {'tracks':tracks,'guide':guide}
