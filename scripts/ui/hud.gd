@tool
class_name Hud
extends Control
## 现场演奏界面。画面下方悬浮一块毛玻璃总谱坞，十条轨道里同一时刻只展开五条，
## 正在操作的那条放大。其余五条缩成坞左上的小圆点，仍然可以点、可以按数字键。
## 音符从右向左滚进每行判定线上的圆形键：圆点是点按，带头的胶囊是按住，金色菱形是主拍。
## 坞上方是空格提示牌、操作图例和连击，左上角是段落卡。

const Palette := preload("res://scripts/core/g.gd")
const UI := preload("res://scripts/ui/ui_kit.gd")
const Slots := preload("res://scripts/ui/hud_slots.gd")
const Fx := preload("res://scripts/ui/hud_fx.gd")
const INK := Palette.INK
const PAPER := Palette.PAPER
const GOLD := Palette.GOLD
const GRAY := Palette.GRAY
const MUTED := Color("B3A9D3")
const INDIGO := Color("22194F")
const ROW_A := Color("0A071D")
const ROW_B := Color("22194F")

const PREVIEW_SCORE := preload("res://data/live_score.json")
const BUILTIN_SONG := preload("res://data/song.json")
const CHINESE_FONT := preload("res://assets/fonts/chinese.tres")
const NUMBER_FONT := preload("res://assets/fonts/Anton-Regular.ttf")

# 版面。数值是 1920×1080 画布下的像素，窗口缩放由 Godot 的拉伸处理。
const DOCK_H := 300.0
const DOCK_MAX_W := 1560.0
const DOCK_SIDE := 96.0
const DOCK_BOTTOM := 28.0
const PAD_X := 28.0
const PAD_TOP := 12.0
const HEADER_H := 34.0
const FOOTER_H := 22.0
const PAD_BOTTOM := 10.0
const ROW_GAP := 5.0
const LABEL_W := 232.0
const LANE_INSET := 18.0
const DOT_D := 26.0
const DOT_GAP := 8.0
const CHIP_H := 56.0
const CARD_GAP := 16.0
const PAST := 1.0
const AHEAD := 6.0
const LATE := 0.30
const HOLD_MIN := 0.7
const APPROACH := 1.5
const LEGEND_BARS := 4

@export var imported_chart := false

var tracks: Array
var played: Array[Dictionary]
var colors: Array[Color] = []
var starts := PackedInt32Array()
var bed: Array
var section_name := ""
var beat := -4.0
var bar := 1
var hits := 0
var guide_lane := -1
var guide_beat := INF
var held_lanes := {}
var combo := 0:
	set(value):
		if value > combo:
			_pop = 1.0
		combo = value
var slots := Slots.new()
var fx := Fx.new()

var _judge_text := ""
var _judge_color := Color.WHITE
var _time := 0.0
var _pop := 0.0
var _energy := PackedFloat32Array()
var _pads := {}
var _legend_a := 1.0
var _f_cn: Font = CHINESE_FONT
var _f_num: Font = NUMBER_FONT
var _dock := Rect2()
var _rows: Array[Rect2] = []
var _lane_left := 0.0
var _lane_right := 0.0
var _mark := 0.0
var _ppb := 100.0
var _header_y := 0.0
var _rows_top := 0.0
var _rows_bottom := 0.0
var _section_rect := Rect2()
var _prompt_rect := Rect2()
var _stats_rect := Rect2()
var _legend_rect := Rect2()

@onready var _dock_panel: Control = $Dock
@onready var _section_panel: Control = $SectionCard
@onready var _prompt_panel: Control = $PromptCard
@onready var _stats_panel: Control = $StatsCard
@onready var _legend_panel: Control = $LegendCard


func setup(rows: Array, marks: Array[Dictionary], peaks: Array) -> void:
	tracks = rows
	played = marks
	bed = peaks
	starts.resize(rows.size())
	_energy.resize(rows.size())
	_rows.clear()
	colors.clear()
	for i in rows.size():
		colors.append(Color(rows[i].color) if imported_chart else Palette.TRACK_COLORS[i % Palette.TRACK_COLORS.size()])
		_rows.append(Rect2())
	slots.setup(rows.size())
	fx.clear()
	combo = 0
	_time = 0.0
	_legend_a = 1.0


func _ready() -> void:
	if not Engine.is_editor_hint():
		_f_cn = G.font("cn")
		_f_num = G.font("num")
	else:
		var preview_marks: Array[Dictionary] = []
		for track in PREVIEW_SCORE.data.tracks:
			preview_marks.append({})
		var rows: Array = PREVIEW_SCORE.data.tracks.slice(0, 3) if imported_chart else PREVIEW_SCORE.data.tracks
		setup(rows, preview_marks, [] if imported_chart else PREVIEW_SCORE.data.bed)
		section_name = "前奏"
		guide_lane = 0
		guide_beat = 0.0
	slots.update(0.0, _time, tracks, starts, beat, held_lanes, guide_lane, guide_beat, _pads)
	_layout()


func set_judge(text: String, color: Color) -> void:
	_judge_text = text
	_judge_color = color


## 一次起音。landed 表示命中了谱面上的一个新音符，offset 是命中时刻减去音符时刻（秒）。
func strike(lane: int, landed: bool, offset := 0.0) -> void:
	if lane < 0 or lane >= _energy.size():
		return
	_energy[lane] = 1.0
	slots.note_strike(lane, _time)
	var c := judge_center(lane)
	var rad := _judge_radius(lane)
	fx.burst(c, colors[lane], rad, landed)
	if landed:
		combo += 1
		if imported_chart:
			return
		var perfect := absf(offset) < 0.07
		fx.pop(c + Vector2(rad + 14.0, 0.0), "PERFECT" if perfect else "GOOD",
			GOLD if perfect else PAPER, 24 if perfect else 20)


## 主拍漏掉了。连击清零，在对应的判定键上浮出灰色的 MISS。
func miss(lane: int) -> void:
	# 只有玩家正在演奏、或者刚断掉一串连击时才提示。纯听歌时每个主拍都弹字会很吵。
	var engaged := combo > 0 or _time - slots.last_strike_t < 6.0
	combo = 0
	if engaged and lane >= 0 and lane < slots.n and slots.vis[lane] > 0.5:
		fx.pop(judge_center(lane) + Vector2(_judge_radius(lane) + 14.0, 0.0), "MISS", UI.fade(GRAY, 0.95), 18)


func select_pad(device: int, lane: int) -> void:
	if lane < 0:
		_pads.erase(device)
	else:
		_pads[device] = lane


func _pulse() -> float:
	return 0.0 if Engine.is_editor_hint() else G.beat_pulse


func _beat_len() -> float:
	return 60.0 / float(BUILTIN_SONG.data.bpm) if Engine.is_editor_hint() else Clock.beat_len


func _process(dt: float) -> void:
	if tracks.is_empty():
		return
	_time += dt
	_pop = move_toward(_pop, 0.0, dt * 3.2)
	for i in _energy.size():
		_energy[i] = move_toward(_energy[i], 0.0, dt * 2.5)
	var now_beat := beat
	slots.update(dt, _time, tracks, starts, now_beat, held_lanes, guide_lane, guide_beat, _pads)
	fx.update(dt)
	# 图例前四小节完整显示，之后退成淡影；鼠标在坞上或图例上时重新亮起。
	var mouse := get_local_mouse_position()
	var hover := _dock.has_point(mouse) or _legend_rect.has_point(mouse)
	var want := 1.0 if (bar <= LEGEND_BARS or hover) else 0.0
	_legend_a = lerpf(_legend_a, want, 1.0 - exp(-dt * (6.0 if want > _legend_a else 1.6)))
	_layout()
	_legend_panel.modulate.a = _legend_a
	_legend_panel.visible = _legend_a > 0.02
	queue_redraw()


# ---------------------------------------------------------------------------
# 版面
# ---------------------------------------------------------------------------

func _place(panel: Control, rect: Rect2) -> void:
	var p := float(panel.get("pad"))
	panel.position = rect.position - Vector2(p, p)
	panel.size = rect.size + Vector2(p, p) * 2.0


func _layout() -> void:
	var w := size.x
	var h := size.y
	var dw := minf(DOCK_MAX_W, w - 2.0 * DOCK_SIDE)
	_dock = Rect2((w - dw) * 0.5, h - DOCK_BOTTOM - DOCK_H, dw, DOCK_H)
	_place(_dock_panel, _dock)
	_section_rect = Rect2(48.0, 40.0, 296.0, 88.0)
	_place(_section_panel, _section_rect)
	_stats_rect = Rect2(w - 48.0 - 296.0, 40.0, 296.0, 88.0)
	_place(_stats_panel, _stats_rect)
	var above := _dock.position.y - CARD_GAP
	_prompt_rect = Rect2(_dock.position.x, above - CHIP_H, 360.0, CHIP_H)
	_place(_prompt_panel, _prompt_rect)
	var lw := minf(700.0, _dock.size.x - 360.0 - 2.0 * CARD_GAP - 40.0)
	_legend_rect = Rect2(_dock.end.x - lw, above - 48.0, lw, 48.0)
	_place(_legend_panel, _legend_rect)

	_lane_left = _dock.position.x + PAD_X + LABEL_W
	_lane_right = _dock.end.x - PAD_X - LANE_INSET
	_ppb = (_lane_right - _lane_left) / (PAST + AHEAD)
	_mark = _lane_left + PAST * _ppb
	_header_y = _dock.position.y + PAD_TOP + HEADER_H * 0.5
	_rows_top = _dock.position.y + PAD_TOP + HEADER_H
	_rows_bottom = _dock.end.y - PAD_BOTTOM - FOOTER_H
	var n := slots.n
	var sum_w := 0.0
	var sum_v := 0.0
	for i in n:
		sum_w += slots.weight(i)
		sum_v += slots.vis[i]
	sum_w = maxf(sum_w, 1.0)
	var unit := (_rows_bottom - _rows_top - ROW_GAP * maxf(sum_v - 1.0, 0.0)) / sum_w
	var y := _rows_top
	var row_x := _dock.position.x + PAD_X
	var row_w := _dock.size.x - 2.0 * PAD_X
	for i in n:
		var hh := unit * slots.weight(i)
		_rows[i] = Rect2(row_x, y, row_w, hh)
		y += hh + ROW_GAP * slots.vis[i]


func _x(at: float) -> float:
	return _mark + (at - beat) * _ppb


func _dot_center(i: int) -> Vector2:
	var left := _dock.position.x + PAD_X + 44.0
	return Vector2(left + slots.dot_x[i] * (DOT_D + DOT_GAP) + DOT_D * 0.5, _header_y)


func _judge_radius(lane: int) -> float:
	if lane < 0 or lane >= _rows.size() or slots.vis[lane] < 0.4:
		return DOT_D * 0.5
	return clampf(_rows[lane].size.y * 0.42, 4.0, 28.0)


## 判定键的中心。轨道折叠时回到它的小圆点上。
func judge_center(lane: int) -> Vector2:
	if lane < 0 or lane >= _rows.size():
		return Vector2(_mark, _header_y)
	if slots.vis[lane] < 0.4:
		return _dot_center(lane)
	return Vector2(_mark, _rows[lane].get_center().y)


func row_rect(index: int) -> Rect2:
	return _rows[index] if index < _rows.size() else Rect2()


func on_score(pos: Vector2) -> bool:
	return _dock.has_point(pos)


## 鼠标位置对应的轨道：展开的行，或者折叠的小圆点。
func lane_at(pos: Vector2) -> int:
	for i in slots.n:
		if slots.vis[i] > 0.5 and _rows[i].has_point(pos):
			return i
	for i in slots.n:
		if slots.vis[i] < 0.5 and _dot_center(i).distance_to(pos) <= DOT_D * 0.75:
			return i
	return -1


# ---------------------------------------------------------------------------
# 绘制
# ---------------------------------------------------------------------------

func _key_name(i: int) -> String:
	return str((i + 1) % 10)


func _draw() -> void:
	if tracks.is_empty():
		return
	_draw_header()
	for i in slots.n:
		_draw_row_bed(i)
	_draw_judge_line()
	for i in slots.n:
		_draw_row(i)
	_draw_footer()
	_draw_section()
	_draw_prompt()
	_draw_stats()
	_draw_legend()
	fx.draw(self, _f_num)


func _draw_header() -> void:
	var hy := _header_y
	var left := _dock.position.x + PAD_X
	if imported_chart:
		UI.text(self, _f_num, _judge_text, Vector2(left + 8.0, hy), 24, _judge_color)
	else:
		UI.text(self, _f_cn, "其余", Vector2(left + 8.0, hy), 14, UI.fade(MUTED, 0.85))
	var mouse := get_local_mouse_position()
	for i in slots.n:
		var a := 1.0 - slots.vis[i]
		if a < 0.03:
			continue
		var col := colors[i]
		var c := _dot_center(i)
		var ahead := Slots.next_distance(tracks[i].events, starts[i], beat)
		var soon := clampf(1.0 - ahead / 2.0, 0.0, 1.0) if ahead < 2.0 else 0.0
		var en := _energy[i]
		var hover := c.distance_to(mouse) <= DOT_D * 0.75
		var r := DOT_D * 0.5 * (1.0 + 0.14 * float(hover) + 0.16 * en)
		UI.disc(self, c, r + 4.0, UI.fade(col, (0.16 * soon + 0.30 * en) * a))
		UI.disc(self, c, r, UI.fade(ROW_B.lerp(col, 0.20 + 0.5 * en + 0.2 * float(hover)), 0.92 * a))
		UI.ring(self, c, r, UI.fade(col, (0.42 + 0.5 * soon) * a), 2.0)
		UI.text(self, _f_num, _key_name(i), c, 14, UI.fade(PAPER, a), 1)
	# 标尺：小节号和拍点。
	for tick in range(ceili(beat - PAST), floori(beat + AHEAD) + 1):
		var x := _x(float(tick))
		var edge := clampf(minf(x - _lane_left, _lane_right - x) / 42.0, 0.0, 1.0)
		if edge <= 0.0:
			continue
		if posmod(tick, 4) == 0:
			UI.box(self, Rect2(x - 1.0, hy - 8.0, 2.0, 16.0), UI.fade(PAPER, 0.30 * edge))
			if tick >= 0:
				UI.text(self, _f_num, "%02d" % (floori(tick / 4.0) + 1), Vector2(x + 9.0, hy), 15, UI.fade(MUTED, edge))
		else:
			UI.disc(self, Vector2(x, hy), 1.7, UI.fade(PAPER, 0.30 * edge))
	var pulse := _pulse()
	UI.diamond(self, Vector2(_mark, hy), 7.5 + 2.5 * pulse, GOLD)


func _draw_row_bed(i: int) -> void:
	var row := _rows[i]
	var vis := slots.vis[i]
	if vis < 0.02 or row.size.y < 3.0:
		return
	var col := colors[i]
	var g := slots.grow[i]
	var en := _energy[i]
	var held := held_lanes.has(i)
	var hover := vis > 0.5 and row.has_point(get_local_mouse_position())
	var fill := (ROW_A if i % 2 == 0 else ROW_B).lerp(col, 0.07 + 0.09 * g + 0.14 * en + (0.10 if held else 0.0))
	if hover:
		fill = fill.lerp(PAPER, 0.08)
	fill.a = (0.50 + 0.12 * g) * vis
	var rad := minf(UI.RADIUS_S, row.size.y * 0.5)
	UI.box(self, row, fill, rad)
	if g > 0.02:
		UI.box(self, row, Color(0, 0, 0, 0), rad, UI.fade(col, 0.34 * g * vis), 2)
	# 拍线。
	var top := row.position.y + minf(6.0, row.size.y * 0.2)
	var hh := row.size.y - 2.0 * minf(6.0, row.size.y * 0.2)
	for tick in range(ceili(beat - PAST), floori(beat + AHEAD) + 1):
		var x := _x(float(tick))
		var edge := clampf(minf(x - _lane_left, _lane_right - x) / 42.0, 0.0, 1.0)
		if edge > 0.0:
			var major := posmod(tick, 4) == 0
			UI.box(self, Rect2(x - 0.75, top, 1.5, hh), UI.fade(PAPER, (0.12 if major else 0.045) * edge * vis))


func _draw_judge_line() -> void:
	var r := Rect2(_mark - 6.0, _rows_top - 2.0, 12.0, _rows_bottom - _rows_top + 4.0)
	UI.box(self, r, UI.fade(GOLD, 0.07))
	UI.box(self, Rect2(_mark - 1.5, r.position.y, 3.0, r.size.y), UI.fade(GOLD, 0.34))


## 第一个还没被弹的音符。返回 {} 表示近期没有。
func _next_event(lane: int) -> Dictionary:
	var events: Array = tracks[lane].events
	var cutoff := beat - LATE / _beat_len()
	var i := starts[lane]
	while i < events.size():
		var e: Dictionary = events[i]
		if float(e.beat) >= cutoff and not played[lane].has(i):
			return {"event": e, "index": i}
		i += 1
	return {}


## 动作 1/2/3 给不同的色调偏移，让同轨不同动作一眼可分
func _act_tint(base: Color, sub: int) -> Color:
	match sub:
		1:
			return base.lerp(Color(1.0, 0.92, 0.55), 0.45)   # 偏金
		2:
			return base.lerp(Color(1.0, 0.60, 0.85), 0.45)   # 偏粉
		_:
			return base


func _hint(lane: int, next: Dictionary) -> Array:
	if held_lanes.has(lane):
		return ["松开收音", MUTED]
	if next.is_empty() or float(next.event.beat) - beat > AHEAD:
		return ["自由补奏", MUTED]
	if next.event.get("guide", false):
		return ["跟主拍", GOLD]
	if float(next.event.length) >= HOLD_MIN:
		return ["按住", PAPER]
	return ["点按", PAPER]


func _draw_row(i: int) -> void:
	var row := _rows[i]
	var vis := slots.vis[i]
	if vis < 0.02 or row.size.y < 6.0:
		return
	var col := colors[i]
	var g := slots.grow[i]
	var held := held_lanes.has(i)
	var cy := row.get_center().y
	var rad := clampf(row.size.y * 0.42, 4.0, 28.0)
	var next := _next_event(i)
	# 左侧：色条、乐器名和一句动作提示。
	var lsize := int(clampf(row.size.y * 0.55, 11.0, 30.0))
	var lx := row.position.x + 26.0
	UI.box(self, Rect2(row.position.x + 10.0, cy - row.size.y * 0.21, 4.0, row.size.y * 0.42), UI.fade(col, vis))
	UI.text(self, _f_cn, str(tracks[i].label), Vector2(lx, cy - 11.0 * g), lsize, UI.fade(col, vis))
	# 动作键位提示（如 鼓 → "1 2 3"），让玩家知道这条轨按哪些键
	if tracks[i].has("key_hint") and str(tracks[i].key_hint) != "":
		UI.text(self, _f_num, "键 " + str(tracks[i].key_hint), Vector2(lx, cy + 34.0 * g), 13, UI.fade(col, 0.7 * vis))
	if g > 0.05:
		var hint := _hint(i, next)
		UI.text(self, _f_cn, hint[0], Vector2(lx, cy + 19.0 * g), 16, UI.fade(hint[1], g * vis))
	for device in _pads:
		if _pads[device] == i:
			UI.text(self, _f_num, "P%d" % (int(device) + 1), Vector2(_lane_left - 34.0, cy), 15, UI.fade(GOLD, vis))
			break
	_draw_notes(i, row, rad, vis, g, next)
	_draw_judge_key(i, rad, cy, vis, g, held, next)


func _draw_notes(lane: int, row: Rect2, rad: float, vis: float, g: float, next: Dictionary) -> void:
	var cy := row.get_center().y
	var col := colors[lane]
	var events: Array = tracks[lane].events
	var bl := _beat_len()
	var tap_r := rad * 0.58
	var index := maxi(0, starts[lane] - 1)
	while index > 0 and float(events[index - 1].beat) + float(events[index - 1].length) >= beat - PAST:
		index -= 1
	var upcoming_hold := false
	if next.has("index") and float(next.event.length) >= HOLD_MIN and not next.event.get("guide", false):
		upcoming_hold = float(next.event.beat) - beat < 3.0
	while index < events.size():
		var e: Dictionary = events[index]
		var at := float(e.beat)
		if at > beat + AHEAD + 0.5:
			break
		var length := float(e.length)
		var head := _x(at)
		var tail := _x(at + length)
		if tail < _lane_left - 4.0:
			index += 1
			continue
		var struck := played[lane].has(index)
		var is_guide: bool = e.get("guide", false)
		var is_hold := length >= HOLD_MIN
		var missed := not struck and (beat - at) > LATE / bl
		var tint := col
		if is_guide:
			tint = col.lerp(GOLD, 0.30)
		var a := vis
		if missed:
			tint = GRAY
			a *= 0.40
		var edge := clampf(minf(head - _lane_left, _lane_right - head) / 40.0, 0.0, 1.0)
		var sounding := struck and held_lanes.has(lane) and at <= beat and beat <= at + length
		if is_hold:
			var x0 := maxf(head, _lane_left)
			if struck and head < _mark:
				x0 = maxf(x0, _mark)
			var x1 := minf(tail, _lane_right)
			if x1 - x0 > 1.0:
				var bh := tap_r * 1.7
				var body := Rect2(x0, cy - bh * 0.5, x1 - x0, bh)
				# 胶囊伸出右边缘时整体淡出，而不是被切一刀。
				var cut := 1.0 if tail <= _lane_right else 0.55
				UI.box(self, body, UI.fade(tint, (0.55 if sounding else 0.22) * a * cut))
				UI.box(self, body, Color(0, 0, 0, 0), -1.0, UI.fade(tint, 0.85 * a * cut), 2 if g > 0.3 else 1)
			if tail <= _lane_right and tail >= _mark and not missed:
				var s := tap_r * 1.15
				UI.box(self, Rect2(tail - s * 0.5, cy - s * 0.5, s, s), UI.fade(tint.lerp(PAPER, 0.45), 0.95 * a), s * 0.28)
		var consumed := struck and head < _mark - 2.0
		if head >= _lane_left - tap_r and head <= _lane_right + tap_r and not (struck and not is_hold and at < beat - 0.03) and not consumed:
			var pos := Vector2(head, cy)
			if is_guide:
				var d := tap_r * 1.55
				UI.diamond(self, pos, d, UI.fade(GOLD, a * edge), UI.fade(INK, 0.45 * a * edge), 1)
				if d >= 17.0:
					UI.text(self, _f_cn, "空格", pos, int(d * 0.64), UI.fade(INK, a * edge), 1)
			else:
				var r := tap_r * (1.18 if is_hold else 1.0)
				# 动作不同 → 色调轻微不同，便于一眼区分
				var sub := int(e.get("sub", 0))
				var act_col := _act_tint(tint, sub)
				UI.disc(self, pos, r, UI.fade(act_col, a * edge))
				if not missed:
					UI.disc(self, pos + Vector2(-r * 0.22, -r * 0.24), r * 0.42, UI.fade(PAPER, 0.50 * a * edge))
				# 鼓面上写动作编号 1/2/3（够大才写，太小时只靠颜色）
				if r >= 9.0 and not missed:
					var num_col := Color.WHITE if int(e.get("sub", 0)) == 0 else INK
					UI.text(self, _f_num, str(sub + 1), pos, int(r * 1.15), UI.fade(num_col, a * edge), 1)
				if is_hold and upcoming_hold and next.index == index and g > 0.4:
					# 即将到来的按住音符：头部上方挂一枚小标签。
					var tag_w := UI.width(_f_cn, "按住", 12) + 14.0
					UI.box(self, Rect2(pos.x - tag_w * 0.5, pos.y - r - 20.0, tag_w, 17.0), UI.fade(INK, 0.55 * g * edge), -1.0, UI.fade(col, 0.7 * g * edge), 1)
					UI.text(self, _f_cn, "按住", pos + Vector2(0, -r - 11.5), 12, UI.fade(PAPER, g * edge), 1)
		index += 1


func _draw_judge_key(lane: int, rad: float, cy: float, vis: float, g: float, held: bool, next: Dictionary) -> void:
	var col := colors[lane]
	var en := _energy[lane]
	var c := Vector2(_mark, cy)
	# 接近圈：下一个音符临近时从外向判定键收缩，重合就是该按的时刻。
	if not next.is_empty():
		var dist := float(next.event.beat) - beat
		if dist < APPROACH:
			var k := clampf(dist / APPROACH, 0.0, 1.0)
			var guide: bool = next.event.get("guide", false)
			var rc := GOLD if guide else col
			UI.ring(self, c, rad + 3.0 + k * rad * (0.5 + 0.65 * g), UI.fade(rc, (1.0 - k) * 0.95 * vis), 2.2 + 1.0 * g)
			if dist <= 0.0:
				UI.disc(self, c, rad * 1.18, UI.fade(rc, 0.14 * vis))
	UI.disc(self, c, rad * (1.0 + 0.30 * en), UI.fade(col, (0.10 + 0.20 * en + (0.14 if held else 0.0)) * vis))
	var fill := INK.lerp(col, 0.16 + 0.55 * en)
	if held:
		fill = col
	UI.disc(self, c, rad, UI.fade(fill, 0.94 * vis))
	UI.ring(self, c, rad - 1.0, UI.fade(col, 0.96 * vis), 2.5 if g > 0.3 else 2.0)
	UI.text(self, _f_num, _key_name(lane), c + Vector2(0.0, 0.5), int(rad * 1.08), UI.fade(INK if held else PAPER, vis), 1)


func _draw_footer() -> void:
	var cy := _dock.end.y - PAD_BOTTOM - FOOTER_H * 0.5
	UI.text(self, _f_cn, "伴奏", Vector2(_dock.position.x + PAD_X + 10.0, cy), 14, UI.fade(MUTED, 0.85))
	if bed.is_empty():
		return
	var lead := float(BUILTIN_SONG.data.lead_beats) if Engine.is_editor_hint() else Clock.lead
	var amber := Palette.TRACK_COLORS[3]
	var x := _lane_left
	while x < _lane_right:
		var t := beat + (x - _mark) / _ppb
		var f := (t + lead) * 4.0
		if f >= 0.0 and f < bed.size() - 1:
			var j := floori(f)
			var v := lerpf(float(bed[j]), float(bed[j + 1]), f - j)
			var amp := maxf(1.5, pow(v, 2.4) * 9.0)
			var edge := clampf(minf(x - _lane_left, _lane_right - x) / 40.0, 0.0, 1.0)
			var past := x < _mark
			var near := exp(-pow((x - _mark) / 60.0, 2.0))
			UI.box(self, Rect2(x - 1.5, cy - amp, 3.0, amp * 2.0), UI.fade(amber, (0.26 if past else 0.60) * edge + 0.3 * near))
		x += 6.0


func _draw_section() -> void:
	var r := _section_rect
	UI.text(self, _f_cn, section_name, Vector2(r.position.x + 28.0, r.position.y + 29.0), 30, PAPER)
	var bars := int(BUILTIN_SONG.data.bars) if Engine.is_editor_hint() else Clock.bars
	UI.text(self, _f_num, "%02d / %d" % [bar, bars], Vector2(r.position.x + 28.0, r.position.y + 55.0), 20, GOLD)
	var track := Rect2(r.position.x + 28.0, r.end.y - 18.0, r.size.x - 56.0, 4.0)
	UI.box(self, track, UI.fade(PAPER, 0.14))
	var done := clampf(float(bar - 1) / maxf(bars, 1.0) + fposmod(beat, 4.0) / 4.0 / maxf(bars, 1.0), 0.0, 1.0)
	UI.box(self, Rect2(track.position, Vector2(maxf(track.size.y, track.size.x * done), track.size.y)), GOLD)


func _draw_prompt() -> void:
	var r := _prompt_rect
	var bl := _beat_len()
	var dist := guide_beat - beat
	var ready := absf(dist) * bl <= 0.24
	var cap := Rect2(r.position.x + 12.0, r.position.y + (r.size.y - 38.0) * 0.5, 84.0, 38.0)
	if guide_lane >= 0 and dist > 0.0 and dist < APPROACH:
		var k := clampf(dist / APPROACH, 0.0, 1.0)
		UI.box(self, cap.grow(k * 12.0), Color(0, 0, 0, 0), -1.0, UI.fade(GOLD, (1.0 - k) * 0.85), 2)
	UI.box(self, cap, GOLD if ready else ROW_B, -1.0, UI.fade(MUTED, 0.0 if ready else 0.5), 0 if ready else 1)
	UI.text(self, _f_cn, "空格", cap.get_center(), 21, INK if ready else PAPER, 1)
	var name := "尾奏" if guide_lane < 0 else str(tracks[guide_lane].label)
	UI.text(self, _f_cn, name, Vector2(cap.end.x + 18.0, r.position.y + 22.0), 24, PAPER)
	var sub := "自由演奏" if guide_lane < 0 else ("现在按" if ready else "跟主拍")
	UI.text(self, _f_cn, sub, Vector2(cap.end.x + 18.0, r.position.y + 43.0), 15, GOLD if ready else UI.fade(MUTED, 0.95))


func _draw_stats() -> void:
	var r := _stats_rect
	var x1 := r.position.x + 28.0
	var x2 := r.position.x + 164.0
	UI.text(self, _f_cn, "连击", Vector2(x1, r.position.y + 24.0), 16, UI.fade(MUTED, 0.95))
	var size_c := int(40.0 * (1.0 + 0.30 * _pop * _pop))
	UI.text(self, _f_num, str(combo), Vector2(x1, r.position.y + 56.0), size_c, GOLD if combo >= 10 else PAPER)
	UI.box(self, Rect2(x2 - 22.0, r.position.y + 18.0, 1.5, r.size.y - 36.0), UI.fade(PAPER, 0.14))
	UI.text(self, _f_cn, "合拍", Vector2(x2, r.position.y + 24.0), 16, UI.fade(MUTED, 0.95))
	UI.text(self, _f_num, str(hits), Vector2(x2, r.position.y + 56.0), 40, PAPER)


func _draw_legend() -> void:
	if not _legend_panel.visible:
		return
	var r := _legend_rect
	var a := _legend_a
	var items := [
		["key", "1–0"], ["txt", "或点轨 演奏"],
		["gap", ""],
		["key", "空格"], ["txt", "跟主拍"],
		["gap", ""],
		["key", "按住"], ["txt", "出声"], ["key", "松开"], ["txt", "收音"],
	]
	if imported_chart:
		items = [
			["key", "1–3 / D F J"], ["txt", "选轨打拍"],
			["gap", ""], ["key", "空格"], ["txt", "打最近一拍"],
		]
	var size := 18
	var total := 0.0
	for it: Array in items:
		match it[0]:
			"key":
				total += UI.width(_f_cn, it[1], size) + size * 1.1 + 8.0
			"txt":
				total += UI.width(_f_cn, it[1], size) + 8.0
			_:
				total += 22.0
	var x := r.position.x + (r.size.x - total) * 0.5
	var cy := r.get_center().y
	for it: Array in items:
		match it[0]:
			"key":
				x += UI.keycap(self, _f_cn, it[1], Vector2(x, cy), size, UI.fade(ROW_B, 0.9 * a), UI.fade(PAPER, a), UI.fade(MUTED, 0.5 * a)) + 8.0
			"txt":
				x += UI.text(self, _f_cn, it[1], Vector2(x, cy), size, UI.fade(MUTED, a)) + 8.0
			_:
				UI.disc(self, Vector2(x + 7.0, cy), 2.0, UI.fade(PAPER, 0.35 * a))
				x += 22.0
