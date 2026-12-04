"""乐理与时间表。所有常量集中在这里，谱面、音频渲染、游戏都从生成的 song.json 读。
结构按 docs/gameplay-design.md 第 14 节：100 小节，BPM 112，约 3 分 34 秒。"""

BPM = 112
BEAT = 60.0 / BPM
BARS = 100
LEAD_BEATS = 4          # 开头 4 拍静音，第一个收缩圈有完整提前量
TAIL = 4.5              # 结束后的余音

# A 自然小调，度数 0 = A3
_MIDI = [57, 59, 60, 62, 64, 65, 67]
CHORD_ROOT = {"Am": 0, "F": 5, "C": 2, "G": 6, "Dm": 3}

# key, 显示名, 起始小节, 小节数, 色板, 和弦循环
SECTIONS = [
    ("intro", "前奏", 1, 4, "intro", ["Am", "F", "C", "G"]),
    ("verse1", "主歌 1", 5, 16, "verse", ["Am", "F", "C", "G"]),
    ("pre", "导歌", 21, 8, "pre", ["F", "G", "Am", "Am"]),
    ("chorus1", "副歌 1", 29, 16, "chorus", ["F", "C", "G", "Am"]),
    ("verse2", "主歌 2", 45, 16, "verse", ["Am", "F", "C", "G"]),
    ("bridge", "桥段", 61, 12, "bridge", ["Dm", "Am", "F", "G"]),
    ("solo", "独奏", 73, 8, "solo", ["Am", "F", "C", "G"]),
    ("final", "副歌 2", 81, 16, "final", ["F", "C", "G", "Am"]),
    ("outro", "尾声", 97, 4, "outro", ["F", "G", "Am", "Am"]),
]

# 从哪一小节起切换视图
VIEWS = [(1, "panel"), (40, "stage"), (42, "panel"), (53, "stage"), (59, "panel"),
         (61, "map"), (65, "panel"), (73, "solo"), (81, "stage"), (89, "panel")]


def degree_midi(d):
    return _MIDI[d % 7] + 12 * (d // 7)


def section_of(bar):
    for s in SECTIONS:
        if s[2] <= bar < s[2] + s[3]:
            return s
    return SECTIONS[-1]


def chord_of(bar):
    s = section_of(bar)
    return s[5][(bar - s[2]) % 4]


def _fold(root_midi):
    """和弦根音折进 53–64，F 和 G 不会跳到高八度，各和弦的梯子音域接近。"""
    return -12 if root_midi >= 65 else 0


def ladder(chord):
    """8 级音阶梯，从和弦根音起的 A 自然小调音阶，和弦音在 0、2、4、7 级。返回 MIDI 音。"""
    r = CHORD_ROOT[chord]
    sh = _fold(degree_midi(r))
    return [degree_midi(r + k) + sh for k in range(8)]


def triad(chord):
    r = CHORD_ROOT[chord]
    sh = _fold(degree_midi(r))
    return [degree_midi(r + k) + sh for k in (0, 2, 4)]


# 最终音高 = ladder(chord)[k] + OCT[乐器]
OCT = {"harp": 12, "marimba": 12, "wind": 12, "bow": 0, "lead": 12, "bell": 12, "bass": -24}
CHORDS = ["Am", "F", "C", "G", "Dm"]


def view_at(bar):
    v = "panel"
    for b, name in VIEWS:
        if b <= bar:
            v = name
    return v


def bar_beat(bar, off=0.0):
    return (bar - 1) * 4 + off


def beat_time(b):
    """歌曲秒。音频开头有 LEAD_BEATS 拍静音。"""
    return (b + LEAD_BEATS) * BEAT


def total_seconds():
    return beat_time(BARS * 4) + TAIL
