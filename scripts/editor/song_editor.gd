extends Control
## 内置标谱器。三轨时间轴 + 波形 + 播放头，边听边打点，随时暂停微调。
##
## 操作
##   空格          播放 / 暂停
##   D F J         在当前播放头位置给鼓 / 吉他 / 钢琴加一个音符
##   ← →           微调选中音符 10 ms（Shift 100 ms）
##   Backspace     删除选中的音符
##   Delete        删除整个选中
##   Ctrl+A        选中当前轨全部
##   1 2 3         速度 0.5x / 1x / 2x
##   [ ]           设循环起 / 止
##   鼠标          点击空白移动播放头；点击音符选中；拖动框选；双击切换长按
##   按钮          清空区间 / 清空轨 / 全部清空 / 对齐节拍 / 保存 / 试玩

const EditorLayout := preload("res://scenes/ui/song_editor.tscn")

const SPAN := 8.0
const LOOKBACK := 0.3
const LANE_NAMES := ["鼓", "吉他", "钢琴"]
const LANE_COLORS := [Color("FF6A2B"), Color("2F6BFF"), Color("B25CFF")]
const LANE_KEYS := [KEY_D, KEY_F, KEY_J]

var song_id := ""
var chart: Dictionary = {}
var lanes: Array = [[], [], []]
var selection := {}            # "lane:idx" -> true
var selected := {}
var playing := false
var speed := 1.0
var t := 0.0
var duration := 0.0
var loop := Vector2(-1.0, -1.0)
var lane := 0
var _player: AudioStreamPlayer
var _wave: Control
var _tl: Control
var _status: Label
var _sel_label: Label
var _drag := {}
var _marquee: ColorRect
var _history: Array = []
var _future: Array = []


func setup(id: String) -> void:
	song_id = id
	chart = SongLibrary.load_chart(id)
	lanes = chart.get("lanes", [[], [], []])
	if lanes.size() < 3:
		lanes = [[], [], []]
	duration = float(chart.get("length", 0.0))
	if duration <= 0.0:
		_fill_duration()
	_build()


func _fill_duration() -> void:
	var audio := SongLibrary.audio_path(song_id)
	var s: AudioStream = SongImport.load_audio(audio) if audio != "" else null
	duration = s.get_length() if s is AudioStream else 0.0
	chart["length"] = duration


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var view := EditorLayout.instantiate()
	add_child(view)
	var layout := view.get_node("Layout")
	var toolbar := layout.get_node("Toolbar")
	var selection_bar := layout.get_node("Selection")
	var transport := layout.get_node("Transport")
	toolbar.get_node("Title").text += " · " + str(chart.get("title", song_id))
	_wave = layout.get_node("Waveform")
	_tl = layout.get_node("Timeline")
	_marquee = _tl.get_node("Marquee")
	_sel_label = selection_bar.get_node("Details")
	_status = transport.get_node("Status")
	_wave.draw.connect(_draw_wave)
	_tl.draw.connect(_draw_timeline)
	_tl.gui_input.connect(_on_tl_input)

	toolbar.get_node("ClearRegion").pressed.connect(_clear_region)
	toolbar.get_node("ClearLane").pressed.connect(_clear_lane)
	toolbar.get_node("ClearAll").pressed.connect(_clear_all)
	toolbar.get_node("Save").pressed.connect(_save)
	toolbar.get_node("Playtest").pressed.connect(_playtest)
	toolbar.get_node("Back").pressed.connect(_back)
	selection_bar.get_node("Delete").pressed.connect(_delete_selection)
	selection_bar.get_node("Snap").pressed.connect(_snap)
	selection_bar.get_node("Hold").pressed.connect(_to_hold)
	selection_bar.get_node("Tap").pressed.connect(_to_tap)
	selection_bar.get_node("Deselect").pressed.connect(_deselect)
	selection_bar.get_node("SetLoop").pressed.connect(_set_loop_from_selection)
	transport.get_node("Play").pressed.connect(toggle_play)
	transport.get_node("Lane").item_selected.connect(func(index: int):
		lane = index
		_refresh()
	)
	transport.get_node("HalfSpeed").pressed.connect(_set_speed.bind(0.5))
	transport.get_node("NormalSpeed").pressed.connect(_set_speed.bind(1.0))
	transport.get_node("DoubleSpeed").pressed.connect(_set_speed.bind(2.0))

	_player = AudioStreamPlayer.new()
	_player.bus = "Bed"
	var audio := SongLibrary.audio_path(song_id)
	if audio != "":
		_player.stream = SongImport.load_audio(audio)
	add_child(_player)


func _set_speed(value: float) -> void:
	speed = value
	_refresh()


# ---------------------------------------------------------------- transport

func toggle_play() -> void:
	if playing:
		pause()
	else:
		play()


func play() -> void:
	if _player.stream == null:
		return
	_player.play(t)
	playing = true


func pause() -> void:
	if playing:
		t = current_time()
	_player.stop()
	playing = false
	_refresh()


func current_time() -> float:
	if not playing:
		return t
	return _player.get_playback_position() + AudioServer.get_time_since_last_mix() \
		- AudioServer.get_output_latency()


func seek(sec: float) -> void:
	var was := playing
	if was:
		_player.stop()
	t = clampf(sec, 0.0, maxf(0.0, duration - 0.02))
	if was:
		_player.play(t)
	_refresh()


func _process(_dt: float) -> void:
	if playing:
		var now := current_time()
		if loop.x >= 0.0 and now >= loop.y:
			seek(loop.x)
		elif now >= duration - 0.05:
			_player.stop()
			playing = false
			t = duration
	_refresh()


# ---------------------------------------------------------------- editing

func _push_history() -> void:
	_history.append(lanes.duplicate(true))
	if _history.size() > 200:
		_history.pop_front()
	_future.clear()


func undo() -> void:
	if _history.is_empty():
		return
	_future.append(lanes.duplicate(true))
	lanes = _history.pop_back()
	_prune_selection()
	_refresh()


func _prune_selection() -> void:
	var keep := {}
	for k in selection:
		var parts := String(k).split(":")
		var l := int(parts[0])
		var i := int(parts[1])
		if l < lanes.size() and i < lanes[l].size():
			keep[k] = true
	selection = keep
	if not selected.is_empty():
		var l: int = selected.get("lane", 0)
		var i: int = selected.get("idx", -1)
		if l >= lanes.size() or i < 0 or i >= lanes[l].size():
			selected = {}


func add_note(lane_i: int, at: float) -> void:
	_push_history()
	var n := {"t": snappedf(at, 0.001), "dur": 0.25, "type": "tap"}
	lanes[lane_i].append(n)
	lanes[lane_i].sort_custom(func(a, b): return a["t"] < b["t"])
	selected = {"lane": lane_i, "idx": lanes[lane_i].find(n)}
	selection = {"%d:%d" % [lane_i, selected["idx"]]: true}
	_refresh()


func _selected_notes() -> Array:
	var out := []
	for k in selection:
		var parts := String(k).split(":")
		var l := int(parts[0])
		var i := int(parts[1])
		if l < lanes.size() and i < lanes[l].size():
			out.append({"lane": l, "idx": i})
	return out


func _delete_selection() -> void:
	var sel := _selected_notes()
	if sel.is_empty():
		return
	_push_history()
	var by_lane := {0: [], 1: [], 2: []}
	for s in sel:
		by_lane[s["lane"]].append(s["idx"])
	for l in 3:
		by_lane[l].sort()
		by_lane[l].reverse()
		for i in by_lane[l]:
			lanes[l].remove_at(i)
	selection = {}
	selected = {}
	_refresh()


func _clear_region() -> void:
	if loop.x < 0.0:
		_flash("先用 [ ] 或「用选中范围设区间」设一个区间")
		return
	_push_history()
	for l in 3:
		var kept := []
		for n in lanes[l]:
			if float(n["t"]) < loop.x or float(n["t"]) > loop.y:
				kept.append(n)
		lanes[l] = kept
	selection = {}
	selected = {}
	_flash("已清空区间内音符")


func _clear_lane() -> void:
	_push_history()
	lanes[lane] = []
	selection = {}
	selected = {}
	_flash("已清空「%s」" % LANE_NAMES[lane])


func _clear_all() -> void:
	_push_history()
	lanes = [[], [], []]
	selection = {}
	selected = {}
	_flash("已清空全部三轨")


func _snap() -> void:
	var sel := _selected_notes()
	if sel.is_empty():
		return
	_push_history()
	var bpm := float(chart.get("bpm", 120.0))
	var grid := 60.0 / bpm / 2.0
	for s in sel:
		var n: Dictionary = lanes[s["lane"]][s["idx"]]
		n["t"] = snappedf(float(n["t"]) / grid, 1.0) * grid
	for l in 3:
		lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	selection = {}
	selected = {}
	_flash("已对齐到 1/8 拍")


func _to_hold() -> void:
	_push_history()
	for s in _selected_notes():
		var n: Dictionary = lanes[s["lane"]][s["idx"]]
		n["type"] = "hold"
		n["dur"] = maxf(float(n["dur"]), 1.0)
	_refresh()


func _to_tap() -> void:
	_push_history()
	for s in _selected_notes():
		var n: Dictionary = lanes[s["lane"]][s["idx"]]
		n["type"] = "tap"
		n["dur"] = 0.25
	_refresh()


func _deselect() -> void:
	selection = {}
	selected = {}
	_refresh()


func _set_loop_from_selection() -> void:
	var sel := _selected_notes()
	if sel.size() < 2:
		_flash("至少选中两个音符")
		return
	var lo := INF
	var hi := -INF
	for s in sel:
		var tt: float = float(lanes[s["lane"]][s["idx"]]["t"])
		lo = minf(lo, tt)
		hi = maxf(hi, tt)
	loop = Vector2(maxf(0.0, lo - 0.1), minf(duration, hi + 0.1))
	_flash("区间 %.2f – %.2f" % [loop.x, loop.y])


# ---------------------------------------------------------------- save

func _save() -> void:
	chart["lanes"] = lanes
	var meta: Dictionary = SongLibrary.read_json("%s/meta.json" % SongLibrary.path_of(song_id), {})
	meta["bpm"] = float(chart.get("bpm", 120.0))
	meta["length"] = duration
	SongLibrary.write_json("%s/meta.json" % SongLibrary.path_of(song_id), meta)
	var err := SongLibrary.save_chart(song_id, chart)
	_flash("已保存" if err == OK else "保存失败 %d" % err)


func _playtest() -> void:
	_save()
	var parent := get_parent()
	_close()
	if parent != null and parent.has_method("play_imported"):
		parent.play_imported(song_id)


func _back() -> void:
	_close()


func _close() -> void:
	if _player != null:
		_player.stop()
	if get_parent() != null and get_parent().has_method("refresh_song_list"):
		get_parent().refresh_song_list()
	queue_free()


# ---------------------------------------------------------------- drawing

func _refresh() -> void:
	if _status == null:
		return
	_status.text = "%s / %s   %d%%   bpm %d   %s" % [
		_fmt(current_time()), _fmt(duration),
		roundi(100.0 * current_time() / maxf(0.01, duration)),
		roundi(float(chart.get("bpm", 120.0))),
		"%sx" % speed,
	]
	var sel := _selected_notes()
	if sel.is_empty():
		_sel_label.text = "无"
	elif sel.size() == 1:
		var s: Dictionary = sel[0]
		var n: Dictionary = lanes[s["lane"]][s["idx"]]
		_sel_label.text = "%s @ %.3fs · %s" % [LANE_NAMES[s["lane"]], float(n["t"]), n["type"]]
	else:
		_sel_label.text = "%d 个" % sel.size()
	_wave.queue_redraw()
	_tl.queue_redraw()


func _fmt(s: float) -> String:
	return "%02d:%05.2f" % [int(s / 60.0), fmod(s, 60.0)]


func _draw_wave() -> void:
	var sz := _wave.size
	var c := _wave
	for i in 3:
		pass
	# 背景
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.035, 0.04, 0.06))
	var mid := sz.y * 0.5
	var now := current_time()
	# 没有 PCM 波形时，用时间刻度代替
	for i in 10:
		var x := sz.x * i / 9.0
		c.draw_line(Vector2(x, 0), Vector2(x, sz.y), Color(1, 1, 1, 0.05))
	var px := sz.x * clampf(now / maxf(0.01, duration), 0.0, 1.0)
	c.draw_line(Vector2(px, 0), Vector2(px, sz.y), Color(0.29, 0.82, 1.0), 2.0)


func _tl_start(center: float) -> float:
	return maxf(0.0, center - SPAN * LOOKBACK)


func _draw_timeline() -> void:
	var sz := _tl.size
	var c := _tl
	var now := current_time()
	var t0 := _tl_start(now)
	var lane_h := sz.y / 3.0
	for l in 3:
		c.draw_rect(Rect2(0, l * lane_h, sz.x, lane_h),
			Color(1, 1, 1, 0.03 if l % 2 == 0 else 0.015))
		c.draw_string(G.font("cn"), Vector2(10, l * lane_h + 24), LANE_NAMES[l],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, LANE_COLORS[l])
	# 节拍网格
	var bpm := float(chart.get("bpm", 120.0))
	var beat := 60.0 / bpm
	var b: float = ceil(t0 / beat) * beat
	while b < t0 + SPAN:
		var x: float = (b - t0) / SPAN * sz.x
		c.draw_line(Vector2(x, 0), Vector2(x, sz.y), Color(1, 1, 1, 0.07), 1.0)
		b += beat
	# 循环区间
	if loop.x >= 0.0:
		var x0 := (loop.x - t0) / SPAN * sz.x
		var x1 := (loop.y - t0) / SPAN * sz.x
		c.draw_rect(Rect2(x0, 0, x1 - x0, sz.y), Color(0.29, 0.82, 1.0, 0.07))
		c.draw_line(Vector2(x0, 0), Vector2(x0, sz.y), Color(0.29, 0.82, 1.0, 0.6), 1.0)
		c.draw_line(Vector2(x1, 0), Vector2(x1, sz.y), Color(0.29, 0.82, 1.0, 0.6), 1.0)
	# 音符
	for l in 3:
		for i in lanes[l].size():
			var n: Dictionary = lanes[l][i]
			var x := (float(n["t"]) - t0) / SPAN * sz.x
			if x < -20 or x > sz.x + 20:
				continue
			var y: float = l * lane_h + lane_h * 0.5
			var w: float = 8.0
			if n["type"] == "hold":
				w = maxf(8.0, float(n["dur"]) / SPAN * sz.x)
			var sel := selection.has("%d:%d" % [l, i])
			var col: Color = LANE_COLORS[l] if not sel else Color.WHITE
			c.draw_rect(Rect2(x, y - 7, w, 14), col)
			if sel:
				c.draw_rect(Rect2(x - 2, y - 10, w + 4, 20), Color.WHITE, false, 2.0)
	# 播放头
	var ph := (now - t0) / SPAN * sz.x
	c.draw_line(Vector2(ph, 0), Vector2(ph, sz.y), Color(0.29, 0.82, 1.0), 2.0)


# ---------------------------------------------------------------- input

func _on_tl_input(ev: InputEvent) -> void:
	var sz := _tl.size
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = ev.position
		if ev.pressed:
			var l := int(clampf(floor(p.y / (sz.y / 3.0)), 0, 2))
			lane = l
			var tt: float = _tl_start(current_time()) + (p.x / sz.x) * SPAN
			var hit := _note_at(l, tt)
			if ev.shift_pressed or ev.ctrl_pressed or ev.meta_pressed:
				if not hit.is_empty():
					var key := "%d:%d" % [hit["lane"], hit["idx"]]
					if selection.has(key):
						selection.erase(key)
					else:
						selection[key] = true
					_refresh()
					return
			_drag = {"x0": p.x, "t0": tt, "lane": l, "moved": false}
		else:
			if not _drag.is_empty() and _drag["moved"]:
				_box_select(_drag["x0"], ev.position.x)
			elif not _drag.is_empty():
				var tt: float = _tl_start(current_time()) + (ev.position.x / sz.x) * SPAN
				var hit := _note_at(int(_drag["lane"]), tt)
				if not hit.is_empty():
					selected = hit
					selection = {"%d:%d" % [hit["lane"], hit["idx"]]: true}
				else:
					selection = {}
					selected = {}
					seek(tt)
			_drag = {}
			_marquee.visible = false
			_refresh()
	elif ev is InputEventMouseMotion and not _drag.is_empty():
		if absf(ev.position.x - float(_drag["x0"])) > 4.0:
			_drag["moved"] = true
			_marquee.visible = true
			var x0 := minf(ev.position.x, float(_drag["x0"]))
			var x1 := maxf(ev.position.x, float(_drag["x0"]))
			_marquee.position = Vector2(x0, 0)
			_marquee.size = Vector2(x1 - x0, sz.y)
	if ev is InputEventMouseButton and ev.double_click:
		var p: Vector2 = ev.position
		var l := int(clampf(floor(p.y / (sz.y / 3.0)), 0, 2))
		var tt2: float = _tl_start(current_time()) + (p.x / sz.x) * SPAN
		var hit := _note_at(l, tt2)
		_push_history()
		if hit.is_empty():
			add_note(l, tt2)
		else:
			var n: Dictionary = lanes[hit["lane"]][hit["idx"]]
			n["type"] = "tap" if n["type"] == "hold" else "hold"
			n["dur"] = maxf(0.25, float(n["dur"])) if n["type"] == "hold" else 0.25
		_refresh()


func _box_select(x0: float, x1: float) -> void:
	var sz := _tl.size
	var t0 := _tl_start(current_time())
	var ta := t0 + minf(x0, x1) / sz.x * SPAN
	var tb := t0 + maxf(x0, x1) / sz.x * SPAN
	selection = {}
	for l in 3:
		for i in lanes[l].size():
			var tt: float = float(lanes[l][i]["t"])
			if tt >= ta and tt <= tb:
				selection["%d:%d" % [l, i]] = true
	selected = {}


func _note_at(l: int, tt: float) -> Dictionary:
	var best := {}
	var best_d := INF
	if l < 0 or l >= lanes.size():
		return best
	for i in lanes[l].size():
		var d: float = absf(float(lanes[l][i]["t"]) - tt)
		if d < best_d:
			best_d = d
			best = {"lane": l, "idx": i}
	if not best.is_empty() and best_d < SPAN * 0.01:
		return best
	return {}


func _unhandled_key_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed:
		return
	var ctrl: bool = ev.ctrl_pressed or ev.meta_pressed
	if ev.keycode == KEY_SPACE:
		toggle_play()
		accept_event()
	elif ctrl and ev.keycode == KEY_A:
		selection = {}
		for i in lanes[lane].size():
			selection["%d:%d" % [lane, i]] = true
		_refresh()
		accept_event()
	elif ctrl and ev.keycode == KEY_Z:
		undo()
		accept_event()
	elif ev.keycode == KEY_BACKSPACE or ev.keycode == KEY_DELETE:
		if not selected.is_empty():
			selection = {"%d:%d" % [selected["lane"], selected["idx"]]: true}
		_delete_selection()
		accept_event()
	elif ev.keycode == KEY_LEFT:
		_nudge(-(0.1 if ev.shift_pressed else 0.01))
		accept_event()
	elif ev.keycode == KEY_RIGHT:
		_nudge(0.1 if ev.shift_pressed else 0.01)
		accept_event()
	elif ev.keycode == KEY_1:
		speed = 0.5
	elif ev.keycode == KEY_2:
		speed = 1.0
	elif ev.keycode == KEY_3:
		speed = 2.0
	elif ev.keycode == KEY_BRACKETLEFT:
		loop.x = current_time()
		accept_event()
	elif ev.keycode == KEY_BRACKETRIGHT:
		loop.y = current_time()
		accept_event()
	elif LANE_KEYS.has(ev.keycode) and not ev.echo:
		add_note(LANE_KEYS.find(ev.keycode), current_time())
		accept_event()


func _nudge(dt: float) -> void:
	var sel := _selected_notes()
	if sel.is_empty() and not selected.is_empty():
		sel = [selected]
	if sel.is_empty():
		return
	_push_history()
	for s in sel:
		var n: Dictionary = lanes[s["lane"]][s["idx"]]
		n["t"] = maxf(0.0, snappedf(float(n["t"]) + dt, 0.001))
	for l in 3:
		lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	_refresh()


var _flash_timer := 0.0


func _flash(msg: String) -> void:
	if _status != null:
		_status.text = msg
