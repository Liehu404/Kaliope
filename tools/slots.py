"""槽位表：每个槽位的类别、乐器、重要度、难度和有谱面的小节范围。"""

SLOTS = {
    "drums":  dict(cls="drum", instrument="airdrum", importance=1.00, difficulty=3,
                   ranges=[[1, 100]], tiers=[[1, 4, 1], [5, 28, 2], [29, 100, 4]]),
    "bass":   dict(cls="key", instrument="button", importance=0.85, difficulty=1, ranges=[[5, 99]]),
    "harp":   dict(cls="string", instrument="harp", importance=0.70, difficulty=2,
                   ranges=[[13, 20], [29, 72], [81, 96]]),
    "chords": dict(cls="string", instrument="accordion", importance=0.60, difficulty=2,
                   ranges=[[21, 44], [61, 72], [81, 96]]),
    "wind":   dict(cls="wind", instrument="wind", importance=0.95, difficulty=2,
                   ranges=[[45, 72], [81, 100]]),
    "keys":   dict(cls="key", instrument="marimba", importance=0.65, difficulty=3,
                   ranges=[[49, 72], [81, 96]], tiers=[[49, 72, 5], [81, 96, 7]]),
    "bow":    dict(cls="string", instrument="bow", importance=0.55, difficulty=3, ranges=[[89, 96]]),
    "shaker": dict(cls="drum", instrument="shaker", importance=0.35, difficulty=1,
                   ranges=[[34, 44], [61, 72], [81, 96]]),
}

# 空中鼓在少鼓面布局里的折叠：谱面的 pad 0 镲、1 嗵鼓、2 军鼓、3 底鼓
DRUM_FOLD = {"1": {"0": 0, "1": 0, "2": 0, "3": 0},
             "2": {"0": 1, "1": 1, "2": 1, "3": 0}}

# 站位编曲的四个区（桥段只用桥段里有谱面的槽位；弓弦还没引入）
ZONES = [
    {"name": "节奏", "slots": ["drums", "shaker"], "color_class": "drum", "icon": "drum"},
    {"name": "低音", "slots": ["bass", "keys"], "color_class": "key", "icon": "bass"},
    {"name": "旋律", "slots": ["wind"], "color_class": "wind", "icon": "wind"},
    {"name": "和声", "slots": ["harp", "chords"], "color_class": "string", "icon": "harp"},
]

# 每次引入新动作：(小节, 技能, 槽位, 提示, 是否合作)。示范 1 小节 + 安全练习
INTROS = [
    (1, "strike", "drums", "挥向亮起的鼓", False),
    (5, "button", "bass", "环合拢时按键", False),
    (13, "harp", "harp", "划过琴弦", False),
    (21, "accordion", "chords", "拉开再合拢", False),
    (30, "allaccent", None, "举高再砸下", True),
    (34, "shaker", "shaker", "摇一摇", False),
    (40, "clap", None, "和邻座击掌", True),
    (45, "wind", "wind", "举到嘴边吹", False),
    (49, "marimba", "keys", "敲亮起的键", False),
    (53, "string", None, "拨响琴弦", True),
    (61, "position", None, "站进一个区", True),
    (71, "solo", None, "独奏来了", True),
    (81, "mirror", None, "和搭档同步", True),
    (85, "pass", None, "接住光球", True),
    (89, "bow", "bow", "来回拉弓", False),
]

# 安全练习（没有惩罚，只加奖励）。示范小节本身不在里面，见 INTROS
SAFE = [[2, 4], [6, 8], [14, 16], [22, 24], [31, 33], [35, 37], [41, 41], [46, 48],
        [50, 52], [54, 58], [62, 64], [82, 84], [86, 88], [90, 92]]

# 视图切换后的第一小节、蓄力小节：这些小节里所有槽位的事件都只给 AI 播放，不出目标球
TRANSITION = [32, 40, 42, 53, 59, 61, 65, 73, 81, 89, 92, 99]


def active(slot, bar):
    return any(a <= bar <= b for a, b in SLOTS[slot]["ranges"])
