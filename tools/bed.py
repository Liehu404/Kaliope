"""铺底渲染：和弦长音、低频、缓慢闪烁的琶音和空气。没有任何玩家槽位的声音。
每个段落一组参数，所以单听铺底就有起伏；玩家触发的采样叠上去才是完整的歌。"""
import numpy as np

import theory as T
import voices_fx as FX
from synth import SR, place, reverb

BAR = 4 * T.BEAT
CUT_STEPS = (1200, 2000, 3000, 4200)

# pad：和弦长音增益；cut：低通截止 (起, 止)；sub：低频增益；arp：琶音形式 (none/sparse/q/e) 与增益
CFG = {
    "intro":   dict(pad=0.55, cut=(0, 1), sub=0.0, arp="sparse", ag=0.30),
    "verse1":  dict(pad=0.70, cut=(1, 1), sub=0.45, arp="q", ag=0.26),
    "pre":     dict(pad=0.80, cut=(1, 2), sub=0.55, arp="e", ag=0.28),
    "chorus1": dict(pad=1.00, cut=(2, 3), sub=0.75, arp="e", ag=0.40),
    "verse2":  dict(pad=0.75, cut=(1, 2), sub=0.50, arp="e", ag=0.28),
    "bridge":  dict(pad=0.85, cut=(0, 1), sub=0.0, arp="q", ag=0.24),
    "solo":    dict(pad=0.60, cut=(1, 1), sub=0.50, arp="sparse", ag=0.22),
    "final":   dict(pad=1.05, cut=(2, 3), sub=0.80, arp="e", ag=0.44),
    "outro":   dict(pad=0.80, cut=(1, 0), sub=0.35, arp="sparse", ag=0.24),
}
ARP_STEPS = {"sparse": (0, 4), "q": (0, 2, 4, 6), "e": tuple(range(8))}
ARP_ORDER = (0, 1, 2, 3, 2, 1, 2, 3)

_pads, _subs, _glass = {}, {}, {}


def _pad(m, dur, cut_i):
    k = (m, round(dur, 3), cut_i)
    if k not in _pads:
        _pads[k] = FX.pad_note(m, dur, CUT_STEPS[cut_i], att=0.5, rel=1.4)
    return _pads[k]


def _sub(m, dur):
    k = (m, round(dur, 3))
    if k not in _subs:
        _subs[k] = FX.sub_note(m, dur)
    return _subs[k]


def _gl(m):
    if m not in _glass:
        _glass[m] = FX.glass(m)
    return _glass[m]


def _bar(buf, bar):
    sk, _, start, nb, _, _ = T.section_of(bar)
    c = CFG[sk]
    k = (bar - start) / max(nb - 1, 1)
    cut_i = int(round(c["cut"][0] + (c["cut"][1] - c["cut"][0]) * k))
    t0 = T.beat_time((bar - 1) * 4)
    tri = T.triad(T.chord_of(bar))
    dur = BAR + (T.TAIL * 0.7 if bar == T.BARS else 0.0)
    fade = 1.0
    if sk == "outro":
        fade = 1.0 - 0.18 * (bar - start)
    voicing = [tri[0], tri[1], tri[2], tri[0] + 12]
    for i, m in enumerate(voicing):
        place(buf, _pad(m, dur, cut_i), t0, c["pad"] * fade * (0.9 if i == 3 else 1.0), (-0.45, 0.1, 0.45, -0.15)[i])
    if c["sub"] > 0:
        place(buf, _sub(tri[0] - 24, BAR), t0, c["sub"] * fade, 0.0)
    notes = [tri[0] + 12, tri[1] + 12, tri[2] + 12, tri[0] + 24]
    for e in ARP_STEPS[c["arp"]]:
        n = notes[ARP_ORDER[(e + 2 * (bar % 2)) % 8]]
        accent = 1.0 if e % 4 == 0 else 0.7
        place(buf, _gl(n), t0 + e * T.BEAT / 2, c["ag"] * accent * fade, (-0.55, 0.55)[e % 2])


def _transitions(buf):
    """段落切换处：切换前一小节的气声上扫，切换点的低频下坠。"""
    for sk, _, start, _, _, _ in T.SECTIONS[1:]:
        t = T.beat_time((start - 1) * 4)
        place(buf, FX.air_swell(BAR), t - BAR, 0.20, 0.0)
        if sk in ("chorus1", "final"):
            place(buf, FX.sub_drop(), t, 0.7, 0.0)
        elif sk in ("bridge", "verse2"):
            place(buf, FX.sub_drop(), t, 0.35, 0.0)
    place(buf, FX.air_swell(T.LEAD_BEATS * T.BEAT, 300, 4000), 0.0, 0.10, 0.0)


def render_bed(target_rms_db=-20.0):
    n = int(T.total_seconds() * SR)
    buf = np.zeros((n, 2))
    for bar in range(1, T.BARS + 1):
        _bar(buf, bar)
    _transitions(buf)
    buf = reverb(buf, 0.38)
    fade = int(0.35 * SR)
    buf[-fade:] *= np.linspace(1, 0, fade)[:, None]
    buf *= 10 ** (target_rms_db / 20) / np.sqrt(np.mean(buf ** 2))
    peak = np.max(np.abs(buf))
    if peak > 0.92:
        buf *= 0.92 / peak
    return buf
