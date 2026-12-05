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

const ChartUI := preload("res://scenes/ui/chart_play.tscn")

const EARLY := 0.18
const LATE := 0.20
const LANE_KEYS := [KEY_D, KEY_F, KEY_J]

var rig: CamRig
var stage: Stage
var chart: Dictionary
var notes: Array = []          # [{t, dur, type, lane, hit, judged}]
var playing := false
var t := 0.0
var hits := 0
var total := 0
var any_miss := false
var _player: AudioStreamPlayer
var _hold := {}                # lane -> note
var _canvas: Control
var _nodes: Array[Dictionary] = []
var _lane_labels: Array[Label] = []
var _judge_label: Label
var _acc_label: Label
var _combo_label: Label
var _finish_t := 0.0
var _active := false


func start(camera: CamRig, venue: Stage, data: Dictionary, audio: String) -> void:
	rig = camera
	stage = venue
	chart = data
	_player = AudioStreamPlayer.new()
	_player.bus = "Bed"
	_player.stream = Clock._decode(audio)
	add_child(_player)

	_build_notes()
	_build_ui()

	Clock.load_external(chart, audio)
	Clock.t = 0.0
	Clock._seek(0.0)
	Clock.mode = "song"
	Clock._done = false
	t = 0.0
	Clock.start_song()
	_player.play(0.0)

	rig.live = true
	rig.set_view("stage")
	if stage != null:
		stage.set_performing(true)
		stage.show_poster(stage.title_text, str(chart.get("title", "")), "num")
		rig.subject = stage.focus_instrument("guitar")
	G.set_palette("chorus")
	_active = true
	playing = true
	_finish_t = float(chart.get("length", 0.0)) + 1.5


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
	var overlay := ChartUI.instantiate()
	add_child(overlay)
	_canvas = overlay.get_node("HUD")
	_acc_label = _canvas.get_node("Accuracy")
	_combo_label = _canvas.get_node("Hits")
	_judge_label = _canvas.get_node("Judgement")
	for name in ["Drums", "Guitar", "Keys"]:
		_lane_labels.append(_canvas.get_node(name))

	for note in notes:
		var template: ColorRect = _lane_labels[note.lane].get_node("Note")
		var rect := template.duplicate() as ColorRect
		_canvas.add_child(rect)
		_nodes.append({"note": note, "node": rect, "size": template.size})


func _process(dt: float) -> void:
	if not _active or not playing:
		return
	t = Clock.t
	_draw()
	_expire()
	if t >= _finish_t:
		_finish()


func _draw() -> void:
	var vp := _canvas.get_viewport_rect().size
	var h := vp.y
	var speed := h * 0.55

	_acc_label.text = "ACC  %d%%" % roundi(100.0 * hits / maxf(1.0, float(_judged())))
	_combo_label.text = "" if hits == 0 else str(hits)

	for entry in _nodes:
		var node: ColorRect = entry.node
		var note: Dictionary = entry.note
		var lane := _lane_labels[note.lane]
		var note_size: Vector2 = entry.size
		var y := lane.position.y - 14.0 - (float(note.t) - t) * speed
		node.position = Vector2(lane.position.x + 40.0 - note_size.x * 0.5, y - note_size.y * 0.5)
		node.visible = y > -40.0 and y < h + 40.0 and not note.hit
		if note.type == "hold":
			node.size.y = maxf(note_size.y, float(note.dur) * speed)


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
	_judge_label.add_theme_color_override("font_color", G.pal[5] if best_dt < 0.07 else G.pal[4])


func _release(lane: int) -> void:
	_hold.erase(lane)


func _play_click(lane: int, dt: float) -> void:
	if stage != null:
		stage.strike(stage.members[["drummer", "guitar", "keys"][lane]], 0.85)
	# 内置采样里挑一个近似音色，够玩家听见"自己打中了"
	var name: String = ["kick", "snare", "hat"][lane]
	if Sfx.has_sample(name):
		Sfx.play(name, -6.0, float(lane) * 20.0)
	G.punch(0.6)
	G.add_shake(0.15)


func close() -> void:
	_active = false
	playing = false
	_player.stop()
	Clock.stop()
	Clock.load_builtin()
	queue_free()


func _finish() -> void:
	playing = false
	_active = false
	_player.stop()
	Clock.stop()
	var completeness := float(hits) / maxf(1.0, float(total))
	finished.emit(completeness, hits)
	queue_free()
