extends Control
## Four recorded instrument lanes share one beat line and one transport.

const UI := preload("res://scripts/ui/ui_kit.gd")
const GUIDE := preload("res://data/final_track_guide.json")
const KEYS := ["F", "G", "H", "J"]
const TRACKS := ["drummer", "bass", "guitar", "keys"]
const LABELS := ["鼓组", "贝斯", "吉他", "长音"]
const PAD := Rect2(132.0, 865.0, 408.0, 100.0)
const FIRST_Y := 797.0
const ROW_H := 52.0
const LEFT := 798.0
const JUDGE := 945.0
const RIGHT := 1775.0
const PX_PER_SECOND := 194.0
const AHEAD := (RIGHT - JUDGE) / PX_PER_SECOND
const PAST := (JUDGE - LEFT) / PX_PER_SECOND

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
	if not is_instance_valid(performance) or _cn == null or size.x < 100.0 or size.y < 100.0:
		return
	var unit := _layout_scale()
	draw_set_transform(_layout_origin(unit), 0.0, Vector2.ONE * unit)
	var t: float = performance.clock_time
	var cue: Dictionary = performance.current_cue()
	_draw_banner(t)
	var paper := PackedVector2Array([Vector2(176, 694), Vector2(574, 694), Vector2(613, 723),
		Vector2(1772, 723), Vector2(1825, 766), Vector2(1825, 1016), Vector2(1771, 1045),
		Vector2(126, 1045), Vector2(89, 1014), Vector2(89, 754), Vector2(124, 723), Vector2(147, 723)])
	UI.polygon(self, paper, UI.fade(UI.INK, 0.965), UI.fade(UI.PAPER, 0.48), 2.0)
	draw_line(Vector2(147, 723), Vector2(176, 694), UI.ACID, 3.0, true)
	draw_line(Vector2(583, 741), Vector2(583, 1014), UI.fade(UI.PAPER, 0.24), 1.5, true)
	if performance.four_hands:
		_draw_challenge(cue, t)
	else:
		_draw_guided(cue, t)
	_draw_tracks(cue, t)


func _layout_scale() -> float:
	return minf(size.x / 1920.0, size.y / 1080.0)


func _layout_origin(unit: float) -> Vector2:
	return Vector2((size.x - 1920.0 * unit) * 0.5, size.y - 1080.0 * unit)


func is_guided_button_at(viewport_point: Vector2) -> bool:
	var unit := _layout_scale()
	var local := get_global_transform_with_canvas().affine_inverse() * viewport_point
	return unit > 0.0 and PAD.has_point((local - _layout_origin(unit)) / unit)


func _draw_banner(t: float) -> void:
	var x := 108.0
	UI.tag(self, Rect2(74, 43, 572, 100), UI.fade(UI.INK, 0.94), 24.0, UI.fade(UI.PAPER, 0.38), 1.4)
	UI.text(self, _cn, str(performance.section().name), Vector2(x, 91), 37, UI.PAPER)
	var now := "%s / %s" % [_fmt_time(t), _fmt_time(ceilf(performance.length()))]
	UI.text(self, _num, now, Vector2(578, 93), 22, UI.fade(UI.PAPER, 0.77), 2)
	draw_line(Vector2(x, 129), Vector2(585, 129), UI.fade(UI.PAPER, 0.26), 2.0)
	var finish := clampf(t / float(performance.length()), 0.0, 1.0)
	draw_line(Vector2(x, 129), Vector2(lerpf(x, 585.0, finish), 129), UI.ACID, 3.0)
	UI.tag(self, Rect2(1528, 43, 318, 89), UI.fade(UI.INK, 0.94), 23.0, UI.fade(UI.PAPER, 0.38), 1.4)
	UI.text(self, _cn, "等你接棒" if performance.waiting_for_player else "已接棒", Vector2(1554, 80), 24, UI.PAPER)
	UI.text(self, _num, "%d / %d" % [performance.hits, performance.cue_count()], Vector2(1812, 85), 40, UI.ACID, 2)


func _draw_guided(cue: Dictionary, t: float) -> void:
	var hold: bool = cue.get("kind", "") == "span"
	var ready: bool = performance.guided_button_ready()
	var down: bool = performance.guided_button_down()
	var waiting: bool = performance.waiting_for_player
	var prepared: bool = performance.prepared
	var until := float(cue.get("at", INF)) - t
	var title := "先听乐队"
	var detail := "黄音符快到竖线时，空格会亮。"
	if waiting:
		title = str(cue.gate)
		detail = "按住空格，听长音进来。" if hold else "按一下空格，歌曲继续。"
	elif prepared:
		if hold:
			title = "继续按住" if down else "声音收住了"
			detail = "松手时长音会变轻。"
		else:
			title = "接到了"
			detail = str(cue.label)
	elif ready:
		title = "现在按住" if hold else "现在按一下"
		detail = str(cue.label)
	elif until <= 1.9:
		title = "长音快到了" if hold else "准备接棒"
		detail = "亮起时按住。" if hold else "亮起时按一下。"
	if ready and down:
		detail = "先松开，再按空格。"
	UI.text(self, _cn, title, Vector2(132, 766), 41, UI.ACID if ready else UI.PAPER)
	UI.text(self, _cn, detail, Vector2(133, 823), 25, UI.fade(UI.PAPER, 0.85))

	var live := ready or (hold and down and prepared)
	var pad := PAD
	if down and prepared:
		pad.position.y += 4.0
	UI.tag(self, pad, UI.ACID if live else UI.fade(UI.PAPER, 0.09), 25.0,
		UI.ACID if live else UI.fade(UI.PAPER, 0.45), 2.0)
	UI.text(self, _cn, "空格", pad.get_center(), 54, UI.INK if live else UI.PAPER, 1)
	var footer := "歌曲已停 · 等你接入" if waiting else "也可点按钮 / 手柄 A"
	UI.text(self, _cn, footer, Vector2(336, 1009), 22, UI.ACID if waiting else UI.fade(UI.PAPER, 0.78), 1)


func _draw_challenge(cue: Dictionary, t: float) -> void:
	var until := float(cue.get("at", INF)) - t
	var keys: Array = cue.get("keys", [])
	var kind := str(cue.get("kind", ""))
	var nearby := not cue.is_empty() and until <= AHEAD
	var title := str(cue.label) if nearby else "先听乐队"
	UI.text(self, _cn, title, Vector2(132, 764), 29, UI.PAPER)
	var instructions := "黄音符由你接入"
	if nearby:
		match kind:
			"phrase":
				var sequence := PackedStringArray()
				for key: int in keys:
					sequence.append(KEYS[key])
				instructions = " › ".join(sequence) + "  ·  起音前完成"
			"relay":
				instructions = "G + H 同按"
			"span":
				instructions = "按住长音 · ← / → 调整"
			_:
				instructions = "到线时点按"
		if performance.label_visible():
			instructions = str(performance.outcome)
	UI.text(self, _cn, instructions, Vector2(133, 819), 25, UI.fade(UI.PAPER, 0.82))
	for hand in KEYS.size():
		var pad := Rect2(132.0 + 103.0 * hand, 864.0, 91.0, 94.0)
		var cued := nearby and keys.has(hand)
		if cued and kind == "phrase" and not performance.prepared:
			cued = int(keys[mini(performance.progress, keys.size() - 1)]) == hand
		UI.tag(self, pad, UI.ACID if cued else UI.fade(UI.PAPER, 0.09), 19.0,
			UI.ACID if cued else UI.fade(UI.PAPER, 0.45), 2.0)
		UI.text(self, _num, KEYS[hand], pad.get_center(), 47, UI.INK if cued else UI.PAPER, 1)
	UI.text(self, _cn, "空格 / 手柄 A 辅助接棒", Vector2(336, 1009), 22, UI.fade(UI.PAPER, 0.78), 1)


func _draw_tracks(cue: Dictionary, t: float) -> void:
	var active: String = performance.cue_role(cue) if not cue.is_empty() else ""
	var partner: String = performance.cue_role(cue, true) if cue.has("partner") else ""
	var cue_near := float(cue.get("at", INF)) <= t + AHEAD
	UI.text(self, _cn, "卡点线", Vector2(JUDGE, 750), 21, UI.ACID, 1)
	_diamond(Vector2(1281, 751), 6.0, UI.ACID)
	UI.text(self, _cn, "你来接", Vector2(1296, 751), 20, UI.PAPER)
	_diamond(Vector2(1451, 751), 5.0, UI.fade(UI.PAPER, 0.59))
	UI.text(self, _cn, "乐队自动演奏", Vector2(1466, 751), 20, UI.fade(UI.PAPER, 0.85))

	for row in TRACKS.size():
		var y := _row_y(row)
		var role: String = TRACKS[row]
		var row_active := cue_near and role in [active, partner]
		if row_active:
			UI.tag(self, Rect2(614.0, y - 23.0, RIGHT + 14.0 - 614.0, 46.0),
				UI.fade(UI.ACID, 0.09), 12.0)
		_draw_track_symbol(row, Vector2(641, y), UI.ACID if row_active else UI.fade(UI.PAPER, 0.73))
		UI.text(self, _cn, LABELS[row], Vector2(672, y), 29, UI.ACID if row_active else UI.PAPER)
		draw_line(Vector2(LEFT, y), Vector2(RIGHT, y), UI.fade(UI.PAPER, 0.26), 1.6, true)
	_draw_beat_grid(t)
	_draw_band_notes(t)
	draw_line(Vector2(JUDGE, 769), Vector2(JUDGE, _row_y(3) + 23.0), UI.fade(UI.ACID, 0.83), 2.8, true)
	_draw_player_notes(t)
	UI.text(self, _cn, "长条到线后按住，点状音符只按一下", Vector2(614, 1008), 21, UI.fade(UI.PAPER, 0.67))


func _draw_track_symbol(row: int, at: Vector2, color: Color) -> void:
	match row:
		0:
			var p := PackedVector2Array([at + Vector2(0, -10), at + Vector2(12, 8), at + Vector2(-12, 8)])
			UI.polygon(self, p, Color.TRANSPARENT, color, 1.9)
		1:
			for y in [-4.0, 4.0]:
				draw_line(at + Vector2(-11.0, y), at + Vector2(11.0, y), color, 2.1, true)
		2:
			UI.slashes(self, at + Vector2(-11, 7), 3, 8.0, 14.0, color)
		_:
			for x in [-8.0, 0.0, 8.0]:
				draw_line(at + Vector2(x, -6.0), at + Vector2(x, 6.0), color, 2.1, true)


func _draw_beat_grid(t: float) -> void:
	var seconds := Clock.beat_len
	var origin := Clock.lead * seconds
	for tick in range(ceili((t - PAST - origin) / seconds), floori((t + AHEAD - origin) / seconds) + 1):
		var x := _note_x(origin + tick * seconds, t)
		var major := posmod(tick, 4) == 0
		draw_line(Vector2(x, 768), Vector2(x, _row_y(3) + 23), UI.fade(UI.PAPER, 0.22 if major else 0.11), 1.25)


func _draw_band_notes(t: float) -> void:
	for row in TRACKS.size():
		var notes: Array = GUIDE.data[TRACKS[row]]
		var first := notes.bsearch(t - PAST)
		for i in range(first, notes.size()):
			var at := float(notes[i])
			if at > t + AHEAD:
				break
			var distance := at - t
			var strength := 0.83 if absf(distance) < 0.065 else (0.25 if distance < 0.0 else 0.49)
			_diamond(Vector2(_note_x(at, t), _row_y(row)), 4.5, UI.fade(UI.PAPER, strength))


func _draw_player_notes(t: float) -> void:
	var cues: Array = performance.score_cues()
	for i in cues.size():
		var cue: Dictionary = cues[i]
		var at := float(cue.at)
		if at > t + AHEAD:
			break
		var hold: bool = cue.kind == "span"
		var finish := at + float(cue.dur) if hold else at
		if finish < t - PAST:
			continue
		var x := _note_x(at, t)
		var x_end := minf(_note_x(finish, t), RIGHT)
		var y := _row_y(TRACKS.find(performance.cue_role(cue)))
		var selected: bool = i == performance.cue_index
		var hit: bool = performance.cue_was_hit(i)
		var missed: bool = not hit and i < performance.cue_index
		var ink := UI.fade(UI.ACID, 0.25 if missed else (1.0 if selected else 0.77))
		if hold and x_end > maxf(LEFT, x):
			var start := maxf(LEFT, x)
			UI.tag(self, Rect2(start, y - 7.5, x_end - start, 15), UI.fade(ink, 0.26), 5.5, ink, 1.4)
		if x < LEFT:
			continue
		if cue.has("partner"):
			var other_y := _row_y(TRACKS.find(performance.cue_role(cue, true)))
			draw_line(Vector2(x, y), Vector2(x, other_y), UI.fade(ink, 0.65), 2.2, true)
			_draw_player_head(Vector2(x, other_y), ink, selected, hit)
		_draw_player_head(Vector2(x, y), ink, selected, hit)


func _draw_player_head(at: Vector2, ink: Color, selected: bool, hit: bool) -> void:
	_diamond(at, 13.0 if selected else 9.0, ink)
	if hit:
		_diamond(at, 3.5, UI.INK)
	elif selected and (performance.waiting_for_player or absf(at.x - JUDGE) < 104.0):
		UI.ring(self, at, 19.0, UI.fade(UI.ACID, 0.55), 1.8)


func _diamond(at: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius), at + Vector2(radius, 0),
		at + Vector2(0, radius), at + Vector2(-radius, 0)]), color)


func _note_x(at: float, t: float) -> float:
	return JUDGE + (at - t) * PX_PER_SECOND


func _row_y(row: int) -> float:
	return FIRST_Y + row * ROW_H


func _fmt_time(at: float) -> String:
	var sec := maxi(0, floori(at))
	return "%02d:%02d" % [sec / 60, sec % 60]
