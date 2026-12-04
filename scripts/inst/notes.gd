class_name Notes
extends RefCounted
## 事件 → 采样名。乐器、AI 兜底、结算回放都用同一张表，所以 AI 播出来的就是谱面本来的声音。

const DRUM := ["drum_crash", "drum_tom", "drum_snare", "drum_kick"]


static func oct(inst: String) -> int:
	return int(Clock.song.get("oct", {}).get(inst, 0))


static func ladder_note(bar: int, idx: int, inst: String) -> int:
	var l: Array = Clock.ladder(Clock.chord_at(bar))
	return int(l[clampi(idx, 0, l.size() - 1)]) + oct(inst)


static func sample(slot: String, ev: Dictionary) -> String:
	match slot:
		"drums":
			return DRUM[clampi(int(ev.get("pad", 3)), 0, 3)]
		"bass":
			return "bass_%d" % int(ev["note"])
		"harp":
			return "harp_%d" % ladder_note(int(ev.get("bar", 1)), int(ev.get("string", 0)), "harp")
		"keys":
			return "marimba_%d" % int(ev["note"])
		"wind":
			return "wind_%d" % int(ev["note"])
		"bow":
			return "bow_%d" % int(ev["note"])
		"shaker":
			return "shaker"
		"chords":
			return "acc_%s" % ev.get("chord", Clock.chord_at(int(ev.get("bar", 1))))
	return ""


static func slot_title(slot: String) -> String:
	return {"lead": "电吉他", "drums": "架子鼓", "bass": "贝斯", "harp": "竖琴", "chords": "手风琴", "wind": "吹奏",
			"keys": "木琴", "bow": "弓弦", "shaker": "沙锤"}.get(slot, slot)


static func slot_class(slot: String) -> String:
	return Clock.song.get("slots", {}).get(slot, {}).get("class", "drum")


static func slot_color(slot: String) -> Color:
	return G.CLASS_COLORS.get(slot_class(slot), Color.WHITE)
