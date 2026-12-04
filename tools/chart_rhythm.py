"""谱面生成（节奏与和声类槽位）：鼓、贝斯、竖琴、手风琴、沙锤。
约束（设计文档 6.4）：同一槽位相邻目标至少相隔半拍，每槽每小节不超过 4 个目标。
这里只管「有什么事件」；哪些小节有人声部、哪些小节不放判定，由 slots.py 和 song_def.py 决定。"""
from theory import OCT, chord_of, ladder, section_of


def ev(slot, bar, off, typ, **kw):
    d = {"slot": slot, "bar": bar, "beat": float((bar - 1) * 4 + off), "type": typ}
    d.update(kw)
    return d


def drums(bar, sk):
    i = (bar - 1) % 4
    sec = section_of(bar)
    last = bar == sec[2] + sec[3] - 1
    o = []

    def add(off, pad, acc=False):
        o.append(ev("drums", bar, off, "strike", pad=pad, accent=acc))

    if sk == "intro":
        add(0, 3, True); add(2, 3)
    elif sk in ("verse1", "verse2"):
        add(0, 3); add(1, 2); add(2, 3); add(3, 2)
    elif sk == "pre":
        if last:
            add(0, 3); add(2, 1); add(2.5, 1); add(3, 1)
        else:
            add(0, 3); add(1, 2); add(2, 3); add(3, 2)
    elif sk in ("chorus1", "final"):
        if i == 0:
            add(0, 0, True); add(1, 2); add(2, 3); add(3, 2)
        elif i == 1:
            add(0, 3); add(1, 2); add(1.5, 3); add(3, 2)
        elif i == 2:
            add(0, 3); add(1, 2); add(2, 3); add(2.5, 3)
        else:
            add(0, 3); add(1, 2); add(2.5, 1); add(3, 1)
    elif sk == "bridge":
        add(0, 3, True); add(1, 2); add(2, 3); add(3, 2)
    elif sk == "solo":
        add(0, 3)
    elif sk == "outro":
        if bar == 100:
            add(0, 0, True)
        elif bar == 99:
            add(0, 3); add(2, 2)
        else:
            add(0, 3); add(2, 3)
    return o


def bass(bar, sk):
    if sk == "intro" or bar == 100:
        return []
    ch = ladder(chord_of(bar))
    if sk in ("chorus1", "final"):
        pat = [(0, 0), (1.5, 0), (2, 4), (3.5, 0)]
    elif sk in ("solo", "outro"):
        pat = [(0, 0)]
    else:
        pat = [(0, 0), (2, 0)]
    return [ev("bass", bar, off, "press", note=ch[idx] + OCT["bass"], idx=idx) for off, idx in pat]


def harp(bar, sk):
    i = (bar - 1) % 4
    if sk in ("intro", "pre", "solo", "outro"):
        return []
    o = []
    if i % 2 == 0:
        if sk in ("chorus1", "final") and i == 2:
            o.append(ev("harp", bar, 0, "sweep", **{"from": 6, "to": 0, "dir": -1}))
        else:
            o.append(ev("harp", bar, 0, "sweep", **{"from": 0, "to": 6, "dir": 1}))
        o += [ev("harp", bar, 2, "pluck", string=4), ev("harp", bar, 3, "pluck", string=2)]
    else:
        o += [ev("harp", bar, off, "pluck", string=s) for off, s in ((0, 0), (1, 2), (2, 4), (3, 3))]
        if sk in ("chorus1", "final"):
            o[-1] = ev("harp", bar, 3, "pluck", string=3)
    return o


def chords(bar, sk):
    """手风琴：风箱开合各一次，每两小节在第 2 拍加一次和弦按钮。"""
    if sk not in ("pre", "chorus1", "bridge", "final"):
        return []
    o = [ev("chords", bar, 0, "bellows", end="open"), ev("chords", bar, 2, "bellows", end="close")]
    if (bar - section_of(bar)[2]) % 2 == 0:
        o.append(ev("chords", bar, 1, "chord", chord=chord_of(bar)))
    return o


def shaker(bar, sk):
    if sk in ("chorus1", "final", "bridge"):
        return [ev("shaker", bar, 0, "shake", len=2), ev("shaker", bar, 2, "shake", len=2)]
    return []
