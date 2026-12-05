extends Control
## Eight actionable stem lanes. All diamonds on this score represent playable audio.

const UI := preload("res://scripts/ui/ui_kit.gd")
const PAD := Rect2(126.0, 799.0, 425.0, 99.0)
const ROW_TOP := 699.0
const ROW_HEIGHT := 42.8
const LABEL_X := 640.0
const LANE_LEFT := 925.0
const JUDGE := 1040.0
const LANE_RIGHT := 1785.0
const SCALE := 215.0
const AHEAD := (LANE_RIGHT - JUDGE) / SCALE
const BACK := (JUDGE - LANE_LEFT) / SCALE

var performance: Node
var _cn: Font
var _num: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cn = G.font()
	_num = G.font("num")


func _process(_dt: float) -> void:
	queue_redraw()


func _unit() -> float:
	return minf(size.x / 1920.0, size.y / 1080.0)


func _origin(unit: float) -> Vector2:
	return Vector2((size.x - 1920.0 * unit) * 0.5, size.y - 1080.0 * unit)


## -1 is the assisted Space pad, 0–7 are named lanes, -2 is the rest of the stage.
func input_at(viewport_point: Vector2) -> int:
	var unit := _unit()
	if unit <= 0.0:
		return -2
	var local := get_global_transform_with_canvas().affine_inverse() * viewport_point
	var point := (local - _origin(unit)) / unit
	if PAD.has_point(point):
		return -1
	var row := floori((point.y - ROW_TOP + ROW_HEIGHT * 0.5) / ROW_HEIGHT)
	if row >= 0 and row < 8 and point.x >= LABEL_X - 28.0 and point.x <= LANE_RIGHT:
		return row
	return -2


func _draw() -> void:
	if not is_instance_valid(performance) or _cn == null or size.x < 10.0 or size.y < 10.0:
		return
	var unit := _unit()
	draw_set_transform(_origin(unit), 0.0, Vector2.ONE * unit)
	var time: float = performance.clock_time
	var targets: Array[Vector2i] = performance.assisted_targets(time - G.offset_ms * 0.001)
	_banner(time)
	var corners := PackedVector2Array([Vector2(144, 602), Vector2(548, 602), Vector2(599, 631),
		Vector2(1780, 631), Vector2(1840, 680), Vector2(1840, 1008), Vector2(1786, 1046),
		Vector2(131, 1046), Vector2(82, 1014), Vector2(82, 662), Vector2(112, 631)])
	UI.polygon(self, corners, UI.fade(UI.INK, 0.97), UI.fade(UI.PAPER, 0.46), 2.0)
	draw_line(Vector2(112, 631), Vector2(144, 602), UI.ACID, 3.0, true)
	draw_line(Vector2(590, 652), Vector2(590, 1019), UI.fade(UI.PAPER, 0.22), 1.5, true)
	_controls(targets, time)
	_score(targets, time)


func _banner(time: float) -> void:
	UI.tag(self, Rect2(74, 43, 572, 100), UI.fade(UI.INK, 0.95), 24.0, UI.fade(UI.PAPER, 0.36), 1.5)
	UI.text(self, _cn, performance.section_name(), Vector2(106, 90), 37, UI.PAPER)
	var t := "%s / %s" % [_fmt(time), _fmt(ceilf(performance.length()))]
	UI.text(self, _num, t, Vector2(582, 91), 22, UI.fade(UI.PAPER, 0.73), 2)
	draw_line(Vector2(105, 129), Vector2(589, 129), UI.fade(UI.PAPER, 0.23), 2.0)
	var position := 105.0 + 484.0 * clampf(time / float(performance.length()), 0.0, 1.0)
	draw_line(Vector2(105, 129), Vector2(position, 129), UI.ACID, 3.0)
	UI.tag(self, Rect2(1456, 43, 390, 89), UI.fade(UI.INK, 0.95), 23.0, UI.fade(UI.PAPER, 0.36), 1.5)
	UI.text(self, _cn, "已发声", Vector2(1485, 83), 27, UI.PAPER)
	UI.text(self, _num, "%d / %d" % [performance.hits, performance.cue_count()], Vector2(1814, 85), 39, UI.ACID, 2)


func _controls(targets: Array[Vector2i], time: float) -> void:
	var recently_hit: bool = time - float(performance.last_hit_at) < 0.32
	var state := "接亮起的 Tag" if targets.is_empty() else "现在按空格"
	if recently_hit:
		state = "已接入 %d 个 Tag" % performance.last_hit_count
	UI.text(self, _cn, state, Vector2(126, 685), 40, UI.ACID if recently_hit or not targets.is_empty() else UI.PAPER)
	UI.text(self, _cn, "空格接当前这拍的声部", Vector2(129, 746), 25, UI.fade(UI.PAPER, 0.83))
	var live := recently_hit or not targets.is_empty()
	UI.tag(self, PAD, UI.ACID if live else UI.fade(UI.PAPER, 0.08), 23.0,
		UI.ACID if live else UI.fade(UI.PAPER, 0.42), 2.0)
	UI.text(self, _cn, "空格", PAD.get_center(), 51, UI.INK if live else UI.PAPER, 1)
	UI.text(self, _cn, "1–8 只接对应轨", Vector2(130, 939), 24, UI.fade(UI.PAPER, 0.79))
	UI.text(self, _cn, "长条可按住，松手收音", Vector2(130, 985), 23, UI.fade(UI.PAPER, 0.75))


func _score(targets: Array[Vector2i], time: float) -> void:
	var lanes: Array = performance.lanes()
	UI.text(self, _cn, "卡点线", Vector2(JUDGE, 660), 22, UI.ACID, 1)
	UI.text(self, _cn, "点状点按 · 长条可保持", Vector2(1785, 660), 22, UI.fade(UI.PAPER, 0.82), 2)
	for lane in lanes.size():
		var y := ROW_TOP + lane * ROW_HEIGHT
		var row: Dictionary = lanes[lane]
		var hot := targets.any(func(id: Vector2i): return id.x == lane)
		var alpha := 0.11 if hot else (0.026 if lane % 2 == 0 else 0.07)
		UI.tag(self, Rect2(616.0, y - 19.0, 1183.0, 38.0), UI.fade(UI.ACID if hot else UI.PAPER, alpha), 9.0)
		UI.text(self, _num, str(lane + 1), Vector2(LABEL_X, y), 26, UI.ACID if hot else UI.fade(UI.PAPER, 0.67))
		UI.text(self, _cn, str(row.label), Vector2(LABEL_X + 45.0, y), 27, UI.ACID if hot else UI.PAPER)
		draw_line(Vector2(LANE_LEFT, y), Vector2(LANE_RIGHT, y), UI.fade(UI.PAPER, 0.24), 1.3, true)
		_tags(row.tags, lane, y, targets, time)
	_grid(time)


func _tags(tags: Array, lane: int, y: float, targets: Array[Vector2i], time: float) -> void:
	var first := _visible_index(tags, time - BACK)
	for index in range(first, tags.size()):
		var tag: Array = tags[index]
		var at := float(tag[0])
		if at > time + AHEAD:
			break
		var hit: bool = performance.was_hit(lane, index)
		var x := JUDGE + (at - time) * SCALE
		var armed := targets.has(Vector2i(lane, index))
		var active: bool = performance.window_contains(tag, time - G.offset_ms * 0.001)
		var color := UI.fade(UI.ACID, 0.98 if active or hit else (0.79 if at >= time else 0.26))
		if performance.is_sustained(tag, lane):
			var start := maxf(x, LANE_LEFT)
			var end := minf(JUDGE + (float(tag[1]) - time) * SCALE, LANE_RIGHT)
			if end > start:
				UI.tag(self, Rect2(start, y - 5, end - start, 10), UI.fade(color, 0.30), 4.0, color, 1.1)
		if x < LANE_LEFT:
			continue
		var p := Vector2(x, y)
		_diamond(p, 10.0 if armed else 7.0, color)
		if hit:
			_diamond(p, 3.0, UI.INK)
		elif armed:
			UI.ring(self, p, 14.0, UI.fade(UI.ACID, 0.53), 1.5)


func _grid(time: float) -> void:
	var beat := Clock.beat_len
	var origin := Clock.lead * beat
	var low := ceili((time - BACK - origin) / beat)
	var high := floori((time + AHEAD - origin) / beat)
	for i in range(low, high + 1):
		var x := JUDGE + (origin + i * beat - time) * SCALE
		draw_line(Vector2(x, 681.0), Vector2(x, 1018.0), UI.fade(UI.PAPER, 0.22 if posmod(i, 4) == 0 else 0.085), 1.2)
	draw_line(Vector2(JUDGE, 679.0), Vector2(JUDGE, 1019.0), UI.fade(UI.ACID, 0.79), 2.2, true)


func _visible_index(tags: Array, time: float) -> int:
	var low := 0
	var high := tags.size()
	while low < high:
		@warning_ignore("integer_division")
		var mid := (low + high) / 2
		if float(tags[mid][1]) < time:
			low = mid + 1
		else:
			high = mid
	return low


func _diamond(at: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2(0, -radius), at + Vector2(radius, 0),
		at + Vector2(0, radius), at + Vector2(-radius, 0)]), color)


func _fmt(at: float) -> String:
	var sec := maxi(0, floori(at))
	return "%02d:%02d" % [floori(sec / 60.0), sec % 60]
