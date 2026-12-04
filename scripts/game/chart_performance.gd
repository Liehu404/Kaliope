extends Node3D
## 导入歌曲的游玩模式：三轨下落式（鼓 / 吉他 / 钢琴），共用舞台与镜头。
##
## 和内置曲目的 performance.gd 一样遵守 KeliPo 的核心规则：
##   每条轨全程自动播放（bed 版本，音符位置挖空）
##   玩家认领的那条轨，只有按中的那一拍才会发声；打错的地方就是缺口
## 导入歌曲没有分离好的平滑床轨，所以这里用同一份音频 + 逐音符切片做不到，
## 初版采用最直接的做法：整轨持续播放作为底音，命中时叠加一个短促的打击音效，
## 让玩家能"听见自己的输入"，谱面判定与完成度按标准规则计算。

signal finished(completeness: float, hits: int)

const EARLY := 0.18
const LATE := 0.20
const LANE_KEYS := [KEY_D, KEY_F, KEY_J]
const LANE_NAMES := ["鼓", "吉他", "钢琴"]
const LANE_COLORS := [Color("FF6A2B"), Color("2F6BFF"), Color("B25CFF")]
const NOTE_H := 22.0

var rig: CamRig
var stage: Stage
var chart: Dictionary
var notes: Array = []          # [{t, dur, type, lane, hit, judged}]
var playing := false
var t := 0.0
var hits := 0
var total := 0
var any_miss := false
var _hold := {}                # lane -> note
var _y_judge := 0.0
var _canvas: Control
var _nodes: Array[Dictionary] = []
var _judge_label: Label
var _acc_label: Label
var _combo_label: Label
var _finish_t := 0.0
var _active := false

const JUDGE_LINE := 0.7


## 返回 false 表示没法开演（没有音频 / 解码失败 / 谱面全空），调用方负责提示。
func start(camera: CamRig, venue: Stage, data: Dictionary, audio: String) -> bool:
	rig = camera
	stage = venue
	chart = data
	var stream: AudioStream = _bus("Clock")._decode(audio)
	if stream == null:
		push_error("[ChartPerformance] 无法解码音频：%s" % audio)
		return false

	# 谱面时长缺失时用音频时长补上，否则开场 1.5 秒就会判"结束"
	var length := float(chart.get("length", 0.0))
	if length <= 0.0:
		length = stream.get_length()
		chart["length"] = length

	_build_notes()
	_build_ui()

	# 唯一的音源就是 Clock 的 bed：load_external 把它设成这首歌，start_song 负责播放。
	# 之前这里再多放一个 _player 会把同一首歌叠两遍、相位对不上。
	_bus("Clock").load_external(chart, audio)
	_bus("Clock").start_song()

	rig.live = true
	rig.set_view("stage")
	if stage != null:
		stage.set_performing(true)
		stage.show_poster("KALIOPE", str(chart.get("title", "")), "num")
		rig.subject = stage.focus_instrument("guitar")
	_bus("G").set_palette("chorus")
	_active = true
	playing = true
	t = 0.0
	_finish_t = length + 1.5
	return true


func _build_notes() -> void:
	notes.clear()
	for lane in 3:
		for e in chart.get("lanes", [])[lane] if chart.get("lanes", []).size() > lane else []:
			notes.append({
				"t": float(e.get("t", 0.0)),
				"dur": float(e.get("dur", 0.25)),
				"type": str(e.get("type", "tap")),
				"lane": lane,
				"hit": false,
				"judged": false,
			})
	notes.sort_custom(func(a, b): return a["t"] < b["t"])
	total = notes.size()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	_canvas = Control.new()
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_canvas)

	_acc_label = _label(Vector2(24, 18), 40, _bus("G").PAPER)
	_combo_label = _label(Vector2(24, 70), 60, _bus("G").GOLD)
	_judge_label = _label(Vector2(24, 140), 48, _bus("G").GOLD)
	_judge_label.text = ""

	for lane in 3:
		var lbl := _label(Vector2(0, 0), 26, LANE_COLORS[lane])
		lbl.text = "%s  %s / 点这一列" % [LANE_NAMES[lane], KEY_to_string(LANE_KEYS[lane])]
		lbl.set_meta("lane_hint", lane)
		_nodes.append({"kind": "hint", "lane": lane, "node": lbl})

	for n in notes:
		var rect := ColorRect.new()
		rect.color = LANE_COLORS[n["lane"]]
		rect.size = Vector2(90, NOTE_H)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_canvas.add_child(rect)
		_nodes.append({"kind": "note", "note": n, "node": rect})


func KEY_to_string(k: int) -> String:
	return OS.get_keycode_string(k)


func _label(pos: Vector2, size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_override("font", _bus("G").font("cn"))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(l)
	return l


func _lane_x(lane: int, w: float) -> float:
	return w * (0.25 + lane * 0.25)


## 鼠标 x → 轨；0.25w 间距下，距离某轨中心 0.12w 以内算命中。
func _lane_at(x: float, w: float) -> int:
	for lane in 3:
		if absf(x - _lane_x(lane, w)) <= w * 0.12:
			return lane
	return -1


## 用名字取 autoload（Clock / Sfx / G）：测试里也能按名字挂上
func _bus(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _process(dt: float) -> void:
	if not _active or not playing:
		return
	t = _bus("Clock").t
	_draw()
	_expire()
	if t >= _finish_t:
		_finish()


func _draw() -> void:
	var vp := _canvas.get_viewport_rect().size
	var w := vp.x
	var h := vp.y
	var judge_y := h * JUDGE_LINE
	var speed := minf(h * 0.55, w * 0.30)   # 每秒走多少像素（超宽/高屏都不会过冲）

	_acc_label.text = "ACC  %d%%" % roundi(100.0 * hits / maxf(1.0, float(_judged())))
	_combo_label.text = "" if hits == 0 else str(hits)

	for entry in _nodes:
		var node: Control = entry["node"]
		if entry["kind"] == "hint":
			var lane: int = entry["lane"]
			node.position = Vector2(_lane_x(lane, w) - 40, judge_y + 14)
			continue
		var n: Dictionary = entry["note"]
		var y: float = judge_y - (n["t"] - t) * speed
		node.position = Vector2(_lane_x(n["lane"], w) - 45, y - NOTE_H / 2)
		node.visible = y > -40 and y < h + 40 and not n["hit"]
		if n["type"] == "hold":
			node.size = Vector2(90, maxf(NOTE_H, n["dur"] * speed))


func _judged() -> int:
	var c := 0
	for n in notes:
		if n["judged"]:
			c += 1
	return c


func _expire() -> void:
	for n in notes:
		if n["judged"]:
			continue
		if t > n["t"] + LATE:
			n["judged"] = true
			any_miss = true
			if n["lane"] in _hold:
				_hold.erase(n["lane"])


func play_input(ev: InputEvent) -> void:
	if not _active or not playing:
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
		# 鼠标：点哪条轨就打哪条轨（和手柄/键盘同一套判定）
		var vp := _canvas.get_viewport_rect().size
		var lane := _lane_at(ev.position.x, vp.x)
		if lane >= 0:
			_press(lane)
		get_viewport().set_input_as_handled()
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var lane := LANE_KEYS.find(ev.keycode)
		if lane >= 0:
			_press(lane)
		elif ev.keycode == KEY_ESCAPE:
			close()
	elif ev is InputEventKey and not ev.pressed:
		var lane := LANE_KEYS.find(ev.keycode)
		if lane >= 0:
			_release(lane)


func _press(lane: int) -> void:
	var best: Dictionary = {}
	var best_dt := INF
	for n in notes:
		if n["judged"] or n["lane"] != lane or n["hit"]:
			continue
		var dt: float = absf(n["t"] - t)
		if dt < best_dt:
			best_dt = dt
			best = n
	if best.is_empty() or best_dt > EARLY + LATE:
		return
	best["hit"] = true
	best["judged"] = true
	hits += 1
	if best["type"] == "hold":
		_hold[lane] = best
	_play_click(lane, best_dt)
	_judge_label.text = "PERFECT" if best_dt < 0.07 else "GOOD"
	_judge_label.modulate = _bus("G").GOLD if best_dt < 0.07 else _bus("G").PAPER


func _release(lane: int) -> void:
	_hold.erase(lane)


func _play_click(lane: int, dt: float) -> void:
	# 内置采样里挑一个近似音色，够玩家听见"自己打中了"
	var name: String = ["drum_kick", "drum_snare", "drum_hat"][lane]
	if _bus("Sfx").has_sample(name):
		_bus("Sfx").play(name, -6.0, float(lane) * 20.0)
	_bus("G").punch(0.6)
	_bus("G").add_shake(0.15)


func close() -> void:
	_active = false
	playing = false
	_bus("Clock").stop()
	_bus("Clock").load_builtin()
	queue_free()


func _finish() -> void:
	playing = false
	_active = false
	_bus("Clock").stop()
	var completeness := float(hits) / maxf(1.0, float(total))
	finished.emit(completeness, hits)
	queue_free()
