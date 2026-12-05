extends Control
## Large hand positions and phrase countdowns for the shared stage screen.

const UI := preload("res://scripts/ui/ui_kit.gd")
const KEY_LABELS := ["F", "G", "H", "J"]
const HAND_LABELS := ["左外", "左内", "右内", "右外"]
const ROLES := {"guitar": "吉他", "bass": "贝斯", "keys": "长音", "drummer": "鼓组"}

var performance: Node
var _cn: Font
var _num: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cn = G.font()
	_num = G.font("num")


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(performance) or _cn == null:
		return
	var w := size.x
	var h := size.y
	if w < 100.0 or h < 100.0:
		return
	var unit := minf(w / 1920.0, h / 1080.0)
	draw_set_transform(Vector2((w - 1920.0 * unit) * 0.5, h - 1080.0 * unit), 0.0, Vector2.ONE * unit)
	var t: float = performance.clock_time
	var entry: Dictionary = performance.section()
	var cue: Dictionary = performance.current_cue()
	_draw_banner(entry, t)
	var paper := PackedVector2Array([Vector2(205, 761), Vector2(866, 761), Vector2(903, 790),
		Vector2(1765, 790), Vector2(1824, 839), Vector2(1824, 1014), Vector2(1771, 1043),
		Vector2(126, 1043), Vector2(96, 1015), Vector2(96, 824), Vector2(136, 790), Vector2(172, 790)])
	UI.polygon(self, paper, UI.fade(UI.INK, 0.965), UI.fade(UI.PAPER, 0.48), 2.0)
	draw_line(Vector2(177, 790), Vector2(204, 762), UI.ACID, 3.0, true)
	draw_line(Vector2(839, 817), Vector2(839, 1018), UI.fade(UI.PAPER, 0.28), 1.6, true)
	_draw_hands(cue, t)
	_draw_prompt(cue, t)


func _draw_banner(entry: Dictionary, t: float) -> void:
	var x := 108.0
	UI.tag(self, Rect2(x - 34.0, 43.0, 572.0, 100.0), UI.fade(UI.INK, 0.94), 24.0,
		UI.fade(UI.PAPER, 0.38), 1.4)
	UI.text(self, _cn, str(entry.name), Vector2(x, 91.0), 37, UI.PAPER)
	var now := "%s / %s" % [_fmt_time(t), _fmt_time(performance.length())]
	UI.text(self, _num, now, Vector2(578.0, 93.0), 22, UI.fade(UI.PAPER, 0.77), 2)
	draw_line(Vector2(x, 129), Vector2(585, 129), UI.fade(UI.PAPER, 0.26), 2.0)
	var finish := clampf(t / float(performance.length()), 0.0, 1.0)
	draw_line(Vector2(x, 129), Vector2(lerpf(x, 585.0, finish), 129), UI.ACID, 3.0)
	UI.tag(self, Rect2(1528, 43, 318, 89), UI.fade(UI.INK, 0.94), 23,
		UI.fade(UI.PAPER, 0.38), 1.4)
	UI.text(self, _cn, "接棒", Vector2(1554, 80), 24, UI.PAPER)
	UI.text(self, _num, "%d / %d" % [performance.hits, performance.cue_count()], Vector2(1812, 85), 40, UI.ACID, 2)


func _draw_hands(cue: Dictionary, t: float) -> void:
	var keys: Array = cue.get("keys", [])
	var until := float(cue.get("at", INF)) - t
	var visible := until <= 2.85
	var progress: int = performance.progress
	var armed: bool = performance.prepared
	var kind := str(cue.get("kind", ""))
	var count: int = keys.size()
	for hand in KEY_LABELS.size():
		var center := Vector2(218.0 + hand * 170.0, 899.0)
		var active := visible and hand in keys
		var cued := active
		if kind == "phrase" and count > 0 and not armed:
			cued = active and int(keys[mini(progress, count - 1)]) == hand
		if kind == "relay" and armed:
			cued = active
		var base := UI.ACID if cued else UI.PAPER
		var a := 0.96 if cued else (0.45 if active else 0.23)
		var fill := base if cued else UI.INK
		var ink := UI.INK if cued else UI.PAPER
		var pad := Rect2(center - Vector2(56.0, 49.0), Vector2(112.0, 98.0))
		UI.tag(self, pad, fill, 25.0, UI.fade(base, a), 2.5)
		UI.text(self, _num, KEY_LABELS[hand], center, 60, UI.fade(ink, 0.99 if active else 0.58), 1)
		UI.text(self, _cn, HAND_LABELS[hand], center + Vector2(0.0, 72.0), 21, UI.fade(base, 0.68), 1)
		if cued:
			var timing := 1.0 - clampf(until / (1.80 if kind == "phrase" else 1.00), 0.0, 1.0)
			var radius := lerpf(76.0, 64.0, timing)
			draw_arc(center, radius, -PI * 0.98, -PI * 0.98 + PI * (0.32 + timing * 0.67), 32,
				UI.fade(UI.ACID, 0.36 + timing * 0.60), 3.6, true)
	UI.text(self, _cn, "空格 / 手柄 A 辅助接棒", Vector2(472.0, 1014.0), 21, UI.fade(UI.PAPER, 0.79), 1)


func _draw_prompt(cue: Dictionary, t: float) -> void:
	var x := 887.0
	var at := float(cue.get("at", INF))
	var until := at - t
	if cue.is_empty() or until > 2.85:
		UI.text(self, _cn, "听乐队往下走", Vector2(x, 864), 42, UI.PAPER)
		if not cue.is_empty():
			UI.text(self, _cn, "下一棒 · " + ROLES[performance.cue_role(cue)], Vector2(x, 948), 26,
				UI.fade(UI.PAPER, 0.73))
			UI.text(self, _num, "%.1f" % until, Vector2(1755, 950), 36, UI.fade(UI.PAPER, 0.72), 2)
		return
	var kind := str(cue.kind)
	var role: String = ROLES[performance.cue_role(cue)]
	UI.text(self, _cn, "%s / %s" % [role, _instruction(kind, cue, t)], Vector2(x, 826), 23, UI.fade(UI.PAPER, 0.76))
	UI.text(self, _cn, str(cue.label), Vector2(x, 884.0), 36, UI.PAPER)
	var armed: bool = performance.prepared
	if armed and t >= at and kind in ["span", "relay"]:
		_draw_expression(x, float(performance.expression), kind)
	else:
		_draw_timing(x, until, float(performance.cue_window(cue)), armed)
	if performance.label_visible():
		UI.text(self, _cn, str(performance.outcome), Vector2(1765.0, 826), 23,
			UI.ACID if armed else UI.fade(UI.PAPER, 0.74), 2)


func _instruction(kind: String, cue: Dictionary, t: float) -> String:
	match kind:
		"phrase":
			if performance.prepared and t > float(cue.at) + 0.18 and cue.get("piece", "") == "hat":
				return "空格或握把按钮收掉尾音"
			var letters: PackedStringArray = []
			for key: int in cue.keys:
				letters.append(KEY_LABELS[key])
			return "在起音前扫过 " + " › ".join(letters)
		"span":
			return "开合握把，或按住后用 ← →"
		"relay":
			return "内侧两手同按，听两层声音交接"
		_:
			return "收缩圈合上时击打"


func _draw_timing(x: float, until: float, window_seconds: float, armed: bool) -> void:
	var y := 962.0
	var end := 1765.0
	draw_line(Vector2(x, y), Vector2(end, y), UI.fade(UI.PAPER, 0.43), 2.0, true)
	for tick in 13:
		var px := lerpf(x, end, float(tick) / 12.0)
		var height := 9.0 if tick % 3 == 0 else 4.0
		draw_line(Vector2(px, y - height), Vector2(px, y + height), UI.fade(UI.PAPER, 0.56), 1.5, true)
	var progress := 1.0 - clampf(until / 2.85, 0.0, 1.0)
	var pos := Vector2(lerpf(x, end, progress), y)
	draw_line(Vector2(lerpf(x, end, 1.0 - window_seconds / 2.85), y), Vector2(end, y),
		UI.fade(UI.ACID, 0.62), 5.0, true)
	UI.diamond(self, pos, 12.0 if armed else 9.0, UI.ACID if armed or until <= window_seconds else UI.PAPER)


func _draw_expression(x: float, amount: float, kind: String) -> void:
	var y := 958.0
	var end := 1765.0
	var center := lerpf(x, end, amount)
	UI.tag(self, Rect2(x, y - 12.0, end - x, 24.0), UI.fade(UI.PAPER, 0.13), 9.0)
	UI.tag(self, Rect2(x, y - 12.0, maxf(2.0, center - x), 24.0), UI.fade(UI.ACID, 0.82), 9.0)
	UI.diamond(self, Vector2(center, y), 16.0, UI.PAPER, UI.INK, 2)
	UI.text(self, _cn, "原声层" if kind == "relay" else "收住", Vector2(x, y + 41), 21, UI.fade(UI.PAPER, 0.76))
	UI.text(self, _cn, "接入层" if kind == "relay" else "展开", Vector2(end, y + 41), 21, UI.fade(UI.PAPER, 0.76), 2)


func _fmt_time(at: float) -> String:
	var sec := maxi(0, floori(at))
	return "%02d:%02d" % [sec / 60, sec % 60]
