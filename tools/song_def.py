"""把各槽位谱面和合作玩法数据拼成 data/song.json，并检查谱面约束。"""
import json
import os
import sys

import chart_melody as M
import chart_rhythm as R
import slots as S
import theory as T

OUT = os.path.join(os.path.dirname(__file__), "..", "data", "song.json")
GENERATORS = {"drums": R.drums, "bass": R.bass, "harp": R.harp, "chords": R.chords,
              "shaker": R.shaker, "wind": M.wind, "keys": M.keys, "bow": M.bow}
# 全场重音的砸下拍：这些拍上的鼓点由合作玩法接管
ALLACCENT = [(32, 33, True), (92, 93, False), (99, 100, False)]


def hit_beat(bar):
    return float((bar - 1) * 4)


def demo_bars():
    """某个槽位自己的示范小节：示范手演奏，不判定。"""
    return {(slot, bar) for bar, _, slot, _, _ in S.INTROS if slot}


def judged(slot, bar, demos):
    v = T.view_at(bar)
    if bar in S.TRANSITION or v in ("stage", "map"):
        return False
    if v == "solo" and slot not in ("drums", "bass"):
        return False
    return (slot, bar) not in demos


def build_events():
    demos = demo_bars()
    hits = {hit_beat(h) for _, h, _ in ALLACCENT}
    out = []
    for bar in range(1, T.BARS + 1):
        sk = T.section_of(bar)[0]
        for slot, gen in GENERATORS.items():
            if not S.active(slot, bar):
                continue
            for e in gen(bar, sk):
                e["judged"] = judged(slot, bar, demos)
                if slot == "drums" and e["beat"] in hits:
                    e["judged"] = False
                    e["coop"] = "allaccent"
                out.append(e)
    out.sort(key=lambda e: (e["beat"], e["slot"]))
    return out


def slot_table():
    out = {}
    for name, s in S.SLOTS.items():
        d = {"class": s["cls"], "instrument": s["instrument"], "importance": s["importance"],
             "difficulty": s["difficulty"], "ranges": s["ranges"]}
        if "tiers" in s:
            d["tiers"] = [{"from": a, "to": b, "level": lv} for a, b, lv in s["tiers"]]
        if name == "drums":
            d["fold"] = S.DRUM_FOLD
        out[name] = d
    return out


def coop():
    c = []
    for charge, hit, first in ALLACCENT:
        c.append({"kind": "allaccent", "charge_bar": charge, "hit_bar": hit,
                  "hit_beat": hit_beat(hit), "first": first})
    c.append({"kind": "clap", "bar": 41, "beats": [160.0, 161.0, 162.0, 163.0], "first": True})
    c.append({"kind": "clap", "bar": 88, "beats": [350.0, 351.0], "first": False})
    c.append({"kind": "string", "from_bar": 54, "to_bar": 58, "events": M.string_events(), "first": True})
    c.append({"kind": "position", "from_bar": 61, "listen_to_bar": 64, "lock_bar": 65,
              "lock_beat": 256.0, "zones": S.ZONES, "first": True})
    c.append({"kind": "solo", "call_bar": 71, "from_bar": 73, "to_bar": 80, "events": M.solo_hints()})
    c.append({"kind": "mirror", "from_bar": 82, "to_bar": 84, "targets": M.mirror_targets(), "first": True})
    c.append({"kind": "pass", "from_bar": 86, "to_bar": 88, "notes": M.pass_notes(), "first": True})
    return c


def intros():
    out = []
    for bar, skill, slot, text, is_coop in S.INTROS:
        d = {"bar": bar, "skill": skill, "text": text, "slot": slot, "coop": is_coop}
        out.append(d)
    return out


def check(events, intro_list):
    errs = []
    by = {}
    for e in events:
        by.setdefault(e["slot"], []).append(e)
    for slot, es in by.items():
        for a, b in zip(es, es[1:]):
            if b["beat"] - a["beat"] < 0.5:
                errs.append(f"{slot} 间隔小于半拍: {a['beat']} {b['beat']}")
        per_bar = {}
        for e in es:
            per_bar[e["bar"]] = per_bar.get(e["bar"], 0) + 1
        if max(per_bar.values()) > 4:
            errs.append(f"{slot} 单小节目标超过 4 个")
    bars = [i["bar"] for i in intro_list]
    for a, b in zip(bars, bars[1:]):
        if b - a < 4:
            errs.append(f"引入间隔不足 4 小节: {a} {b}")
    for e in events:
        if e["judged"] and (e["bar"] in S.TRANSITION or T.view_at(e["bar"]) in ("stage", "map")):
            errs.append(f"过渡或舞台小节里有判定目标: {e['slot']} {e['bar']}")
    return errs


def main():
    events = build_events()
    il = intros()
    errs = check(events, il)
    if errs:
        print("\n".join(errs))
        sys.exit(1)
    lad = {c: T.ladder(c) for c in T.CHORDS}
    song = {
        "bpm": T.BPM, "bars": T.BARS, "lead_beats": T.LEAD_BEATS, "length": round(T.total_seconds(), 3),
        "sections": [{"key": k, "name": n, "start": s, "bars": b, "pal": p} for k, n, s, b, p, _ in T.SECTIONS],
        "views": [{"bar": b, "view": v} for b, v in T.VIEWS],
        "chords": [T.chord_of(b) for b in range(1, T.BARS + 1)],
        "ladders": lad, "oct": T.OCT,
        "slots": slot_table(), "events": events, "intros": il, "coop": coop(),
        "safe": S.SAFE, "transition_bars": S.TRANSITION,
        "keys5": M.KEYS5,
    }
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(song, f, ensure_ascii=False, indent=1)
    n = {}
    for e in events:
        n[e["slot"]] = n.get(e["slot"], 0) + 1
    print("events", len(events), n, "length", song["length"])


if __name__ == "__main__":
    main()
