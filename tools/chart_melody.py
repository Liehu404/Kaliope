"""谱面生成（旋律类槽位）：吹奏、木琴、弓弦，加独奏提示和合作玩法数据。
旋律全部取自当前和弦的 8 级音阶梯，强拍落在和弦音（0、2、4、7 级）。"""
from chart_rhythm import ev
from theory import OCT, chord_of, ladder, section_of

KEYS5 = [0, 2, 3, 4, 6]       # 5 键木琴使用的音阶梯序号

# 吹奏：每个和弦循环 4 小节，每小节是 (起点, 时长, 级)，级就是 3–5 个点的列序号 0..4
_WIND = {
    "verse": [[(0, 4, 2)], [(0, 4, 4)], [(0, 2, 2), (2, 2, 4)], [(0, 4, 2)]],
    "chorus_a": [[(0, 2, 4), (2, 2, 3)], [(0, 2, 4), (2, 2, 2)], [(0, 3, 4), (3, 1, 2)], [(0, 4, 4)]],
    "chorus_b": [[(0, 2, 2), (2, 2, 4)], [(0, 2, 4), (2, 2, 3)], [(0, 2, 2), (2, 2, 4)], [(0, 4, 2)]],
    "bridge": [[(0, 4, 4)], [(0, 2, 4), (2, 2, 2)], [(0, 4, 4)], [(0, 2, 2), (2, 2, 4)]],
    "outro": [[(0, 4, 4)], [(0, 4, 4)], [(0, 4, 2)], [(0, 4, 0)]],
}


def wind(bar, sk):
    sec = section_of(bar)
    i = (bar - sec[2]) % 4
    cyc = (bar - sec[2]) // 4
    if sk in ("verse1", "verse2"):
        pat = _WIND["verse"][i]
    elif sk in ("chorus1", "final"):
        pat = _WIND["chorus_a" if cyc % 2 == 0 else "chorus_b"][i]
    elif sk == "bridge":
        pat = _WIND["bridge"][i]
    elif sk == "outro":
        pat = _WIND["outro"][i]
    else:
        return []
    lad = ladder(chord_of(bar))
    return [ev("wind", bar, off, "long", dur=float(d), level=min(4, lv), note=lad[lv] + OCT["wind"])
            for off, d, lv in pat]


def keys(bar, sk):
    """木琴：每小节 3–4 个单音的琶音骨架，难度 2 只用 5 键序号。"""
    if sk not in ("verse2", "chorus1", "bridge", "final"):
        return []
    sec = section_of(bar)
    i = (bar - sec[2]) % 4
    lad = ladder(chord_of(bar))
    seven = bar >= 81
    if sk in ("verse2", "bridge"):
        pat = [(0, 2), (1.5, 4), (3, 2)] if i % 2 == 0 else [(0, 4), (2, 3), (3, 2)]
    elif not seven:
        pat = [(0, 0), (1.5, 4), (2, 2), (3.5, 6)] if i % 2 == 0 else [(0, 4), (1, 2), (2, 6), (3, 4)]
    else:
        pat = [(0, 4), (1, 5), (2, 4), (3, 2)] if i % 2 == 0 else [(0, 6), (1, 5), (2, 4), (3, 3)]
    return [ev("keys", bar, off, "tap", key=k, note=lad[k] + OCT["marimba"]) for off, k in pat]


def bow(bar, sk):
    if sk != "final":
        return []
    i = (bar - 81) % 4
    k = (2, 4, 4, 7)[i]
    return [ev("bow", bar, 0, "long", dur=4.0, idx=k, note=ladder(chord_of(bar))[k] + OCT["bow"])]


# 独奏提示：AI 在没人独奏时演奏，也在屏幕上暗示音阶梯。(起点, 时长, 级)
_SOLO = [[(0, 2, 4), (2, 2, 5)], [(0, 2, 4), (2, 2, 2)], [(0, 2, 2), (2, 2, 4)], [(0, 2, 1), (2, 2, 2)],
         [(0, 2, 4), (2, 2, 7)], [(0, 2, 5), (2, 2, 4)], [(0, 2, 2), (2, 2, 4)], [(0, 4, 0)]]


def solo_hints():
    out = []
    for n, bar in enumerate(range(73, 81)):
        lad = ladder(chord_of(bar))
        for off, d, k in _SOLO[n]:
            out.append({"beat": float((bar - 1) * 4 + off), "dur": float(d), "idx": k, "note": lad[k] + OCT["lead"]})
    return out


def string_events():
    """人体琴弦 54–58：每小节在第 1、3 拍拨一次，idx 是弦长对应的音阶梯级。"""
    idx = {54: (0, 2), 55: (4, 2), 56: (2, 4), 57: (4, 5), 58: (4, 2)}
    return [{"beat": float((b - 1) * 4 + off), "idx": k}
            for b, ks in idx.items() for off, k in zip((0, 2), ks)]


def mirror_targets():
    """镜像同步 82–84：同一个节奏型重复三次，第三次收尾带切分。x 是目标在光带上的位置。"""
    a = [(0, -0.8), (1, -0.3), (2, 0.3), (3, 0.8)]
    c = [(0, -0.8), (1, -0.3), (2.5, 0.3), (3, 0.8)]
    out = []
    for bar, pat in ((82, a), (83, a), (84, c)):
        out += [{"beat": float((bar - 1) * 4 + off), "x": x} for off, x in pat]
    return out


def pass_notes():
    """传递音符 86–88：每 2 拍一颗音，飞行时间 2 拍，beat 是接住并发声的时刻。"""
    idxs = {86: (4, 2), 87: (2, 4), 88: (4,)}
    out = []
    for bar, ks in idxs.items():
        lad = ladder(chord_of(bar))
        for off, k in zip((0, 2), ks):
            out.append({"beat": float((bar - 1) * 4 + off), "idx": k, "note": lad[k] + OCT["lead"]})
    return out
