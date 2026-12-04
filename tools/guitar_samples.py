"""Render Kaliope's original clean electric guitar multisamples."""
from pathlib import Path
import numpy as np
from scipy.signal import butter, sosfilt
from synth import SR, midi_hz, tvec, write_wav, wav_to_ogg
import tempfile

out=Path(__file__).resolve().parents[1]/'audio/guitar'
out.mkdir(exist_ok=True)
for midi in range(48,85,6):
    t=tvec(3.4)
    f=midi_hz(midi)
    # Pluck position and pickup aperture each attenuate different string modes.
    dry=np.zeros_like(t)
    for n in range(1,min(46,int(13000/f))):
        amp=np.sin(n*np.pi*.19)*np.sin(n*np.pi*.27)/(n**1.32)
        freq=f*n*np.sqrt(1+.000028*n*n)
        dry+=amp*np.cos(2*np.pi*freq*t+.07*n)*np.exp(-t*(1.10+n*.19+n*n*.008))
    rng=np.random.default_rng(midi)
    pick=sosfilt(butter(2,[850,4200],btype='bandpass',fs=SR,output='sos'),rng.normal(size=len(t)))
    amp=np.tanh(1.7*(dry+.065*pick*np.exp(-t/.012)))*(1-np.exp(-t/.002))
    amp=sosfilt(butter(2,4800,fs=SR,output='sos'),amp)
    signal=amp + .12*np.pad(amp[:-int(SR*.043)],(int(SR*.043),0))
    signal*=np.minimum(1,(t[-1]-t)/.07)
    with tempfile.TemporaryDirectory() as d:
        wav=Path(d)/'string.wav';write_wav(str(wav),signal*.80/np.max(np.abs(signal)))
        wav_to_ogg(wav,out/f'pick_{midi}.ogg')
