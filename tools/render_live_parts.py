"""Print finite stereo performance sounds and the scrolling score for the main scene."""
import json
import subprocess
import tempfile
from functools import cache
from pathlib import Path

import numpy as np
from render_phrases import PROJECT, SONG, BEAT, LINES, ROOT, sample, midi, finish, voice
from live_score import build
from synth import place, write_wav, wav_to_ogg, SR

OUT = PROJECT/'audio/live'
OUT.mkdir(exist_ok=True)


@cache
def pitched(family, note):
    sources = list((PROJECT/'audio/samples').glob(f'{family}_*.ogg')) + list((PROJECT/'audio/samples').glob(f'{family}_*.wav'))
    path = min(sources,key=lambda p:abs(int(p.stem.split('_')[-1])-note))
    original = int(path.stem.split('_')[-1])
    x = sample('samples/'+path.name)
    if original==note:
        return x
    return np.interp(np.arange(0,len(x)-1,2**((note-original)/12)),np.arange(len(x)),x)


def finite_note(family,note,seconds):
    # The wind and bow libraries contain a steady tone. Apply one attack and release.
    src = pitched(family,note)
    n = round(seconds*SR)
    t = np.arange(n)/SR
    return np.resize(src,n)*np.minimum(1,t/.045)*np.minimum(1,(seconds-t)/.10)


def render(name):
    strokes=[]
    def add(at,src,role,lane,gain,pan):
        strokes.append((at,src,role,lane,gain,pan))
    tokens=name.split('_')
    instrument=tokens[0]
    minimum,maximum,level,bend = .11,2.28,-2.0,False
    if '_chord_' in name:
        chord=tokens[-1];root=ROOT[chord];third=3 if chord.endswith('m') else 4
        tones=([root+7,root+12,root+third+12,root+19] if instrument=='guitar' else [root,root+7,root+third+12,root+12])
        for i,(n,g,p) in enumerate(zip(tones,[.24,.28,.33,.21],[-.40,.16,-.09,.41])):
            add(i*(.013 if instrument=='guitar' else .003),voice(instrument,n,2.28),instrument,i,g,p)
    elif instrument in ('guitar','keys'):
        _,section,bar,half = tokens
        pitches=[midi(n) for n in LINES[section][int(bar)].split('|')[int(half)].split()]
        starts=(0,.27,.53) if half=='0' else (0,.19,.48)
        for j,(at,n) in enumerate(zip(starts,pitches)):
            add(at,voice(instrument,n,round(starts[j+1]-at-.02 if j<2 else 1.85,3)),instrument,j,[.46,.33,.47][j],[-.18,.04,.17][j])
        minimum,level,bend=starts[-1]+.13,-.7,True
    elif instrument in ('drums','kit','shaker'):
        if instrument=='drums':
            sequence=[(0,'snare'),(.50,'tom'),(.75,'snare'),(1,'kick')]
        elif instrument=='kit':
            sequence=[(0,tokens[1])]
        else:
            sequence=[(0,'shaker'),(.26,'shaker'),(.51,'shaker')]
        for j,(when,piece) in enumerate(sequence):
            file='shaker' if piece=='shaker' else 'drum_'+piece
            lane={'crash':0,'tom':1,'snare':2,'kick':3,'shaker':0}[piece]
            add(when*BEAT,sample(f'samples/{file}.ogg'),'drummer',lane,.47 if j==0 else .31,.10*(-1)**j)
        minimum=maximum=sequence[-1][0]*BEAT+(.62 if name=='kit_crash' else .28)
    elif instrument=='bass':
        if tokens[1]=='fill':
            n=ROOT[tokens[2]]-12
            sequence=[(0,n),(.29,n+7),(.51,n+12)]
        else:
            n=int(tokens[2])
            sequence=[(0,n),(.116,n+12)]
        for j,(at,n) in enumerate(sequence):
            add(at,pitched('bass',n),'bass',n%4,.53 if j==0 else .21,-.09)
        minimum,maximum=.22,.90
    elif instrument=='harp':
        chord,pattern=tokens[1:]
        ladder=SONG['ladders'][chord]
        if pattern in ('up','down'):
            degrees=[0,2,4,7] if pattern=='up' else [7,4,2,0]
        else:
            start=int(pattern)
            degrees=[start,2 if start!=2 else 0,4]
        for j,deg in enumerate(degrees):
            add(.079*j,pitched('harp',ladder[deg]+12),'guitar',deg%4,.44-.053*j,-.3+.17*j)
        minimum,maximum=.079*(len(degrees)-1)+.15,1.4
    elif instrument=='acc':
        x=sample('samples/acc_'+tokens[1]+'.wav')
        t=np.arange(len(x))/SR
        add(0,x*np.minimum(1,t/.045),'keys',1,.46,.12)
        maximum=min(2.28,len(x)/SR)
    elif instrument=='marimba':
        n=int(tokens[2])
        for at,p,g in [(0,n,.51),(.115,n+7,.23)]:
            add(at,pitched('marimba',p),'keys',p%4,g,.20)
        minimum,maximum=.26,1.08
    else:
        n=int(tokens[2])
        # A short written pickup settles on the chart pitch. Holding extends its tail.
        degree=SONG['ladders']['C']
        prev=max(m+12*k for m in degree for k in range(-3,4) if m+12*k<n)
        add(0,finite_note(instrument,prev,.19),'guitar',0,.28,-.20)
        add(.135,finite_note(instrument,n,2.15),'guitar',2,.49,.06)
        minimum,maximum,bend=.31,2.32,True
    buf=np.zeros((round((maximum+.68)*SR),2))
    motion=[]
    for at,src,role,lane,gain,pan in strokes:
        place(buf,src,at,gain,pan)
        if not motion or at-motion[-1][0]>.045:
            motion.append([round(at,3),role,lane,min(1,round(gain*2.6,2))])
    with tempfile.TemporaryDirectory() as tmp:
        path=Path(tmp)/'part.wav'
        write_wav(str(path),finish(buf));wav_to_ogg(path,OUT/(name+'.ogg'))
    return {'min':minimum,'max':maximum,'gain':level,'bend':bend,'motion':motion}


def backing_envelope():
    output=subprocess.check_output(['ffmpeg','-v','error','-i',str(PROJECT/'audio/bed.ogg'),'-f','f32le','-ac','1','-ar','8000','-'])
    pcm=np.frombuffer(output,dtype='<f4')
    width=BEAT*8000/4
    rms=[float(np.sqrt(np.mean(pcm[round(i*width):round((i+1)*width)]**2))) for i in range(int(len(pcm)/width))]
    ceiling=max(np.percentile(rms,97),.001)
    return [round(min(1,(x/ceiling)**.7),3) for x in rms]


if __name__=='__main__':
    score=build()
    parts={row['part'] for track in score['tracks'] for row in track['events']}
    parts.update(part for track in score['tracks'] for part in track['free'].values())
    voices={name:render(name) for name in sorted(parts)}
    score['bed']=backing_envelope()
    for name,data in [('live_score',score),('live_voices',voices)]:
        (PROJECT/'data'/f'{name}.json').write_text(json.dumps(data,ensure_ascii=False,separators=(',',':'))+'\n')
    print(len(parts),'sounds,',sum(len(t['events']) for t in score['tracks']),'notes')
