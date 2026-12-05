extends Control
## 标谱器（重写版）：大字号、每轨一条独立「泳道」，播放时每一帧只画可见区间。
##
## 布局（从上到下）
##   顶栏  标题 / BPM（可改）/ 测速 / 吸附 / 保存 / 试玩 / 返回
##   状态  时间 · 小节·拍 · 视窗 · 选中数 · 分轨进度（大字号，一眼能读）
##   概览  整曲包络 + 视窗框 + 点击跳转
##   泳道  3 条，每条：左边轨头（图标、名称、键、候选数、静音），右边时间区
##         时间区里画：波形背景、小节标尺、候选点、音符（大块）、播放头
##   操作条 播放/暂停 · 快退快进 · 速度 · 选中相关按钮
##
## 性能：
##   - 波形按 (视窗, 像素宽) 烘焙成包络缓存，重画时只画折线
##   - 只绘制视窗内的音符（二分查找起止），不再遍历全曲
##   - PCM 只在加载时读一次；重画合并为每帧最多一次
##   - 状态栏只在数值变化时改文本
##
## 交互见文件末尾的分节说明。

const SongSeparate := preload("res://scripts/song/song_separate.gd")
const SongDetect := preload("res://scripts/song/song_detect.gd")
const TimelineView := preload("res://scripts/editor/timeline_view.gd")

const LANE_NAMES := ["鼓", "贝斯 / 吉他", "其他 / 钢琴"]
const LANE_SHORT := ["鼓", "吉他", "钢琴"]
const LANE_KEYS := [KEY_D, KEY_F, KEY_J]
const LANE_ICONS := ["🥁", "🎸", "🎹"]
const LANE_COLORS := [Color("FF7A3D"), Color("3D8BFF"), Color("BB6CFF")]
const LANE_STEM := ["drums", "bass", "other"]
const LANE_FALLBACK := ["drum_snare", "lead_72", "marimba_72"]
## 子轨道 = 输入动作。前三个对应手柄 A/B/X 或键盘 D/F/J；send 用来区分命中效果。
const SUB_TRACKS := ["动作 1", "动作 2", "动作 3"]
## 标谱的动作键：A / S / D 写子轨 1/2/3（和游玩的 1/2/3、D/F/J 乐器轨区分开）
const ACTION_KEYS := [KEY_A, KEY_S, KEY_D]
const ACTION_NAMES := ["A 重击", "B 普通", "X 轻点"]
const LANE_SPEAKER := ["drum_snare", "bass_note_36", "keys_chord_Am"]

const HEAD_W := 230.0          # 左轨头宽
const LANE_H := 168.0          # 每轨高度
const ROW_GAP := 10.0
const RULER_H := 40.0          # 每轨顶部的小节标尺高度
const MIN_SPAN := 2.0
const MAX_SPAN := 40.0
const DRAG_PX := 5.0
const PAN_SPEED := 1.0           # 平移灵敏度：1 = 内容跟手

const FS_TITLE := 34
const FS_STATUS := 24
const FS_LABEL := 22
const FS_SMALL := 19
const FS_TINY := 15

var song_id := ""
var chart: Dictionary = {}
var lanes: Array = [[], [], []]
var detected: Dictionary = {}
var selection: Dictionary = {}

var playing := false
var speed := 1.0
var t := 0.0                     # 暂停时的播放头/所见时间
var duration := 0.0
var loop := Vector2(-1.0, -1.0)
var lane := 0                    # 当前乐器轨（0..2），键盘打点落到它的当前子轨
var sub := 0                     # 当前子轨 = 动作
var snap_label := "关闭"
var view: TimelineView

var _decoder: Node            # 压缩音频的解码器（挂在本节点下，等引擎帧）
var _player: AudioStreamPlayer
var _scrub: AudioStreamPlayer
var _voice_player: AudioStreamPlayer   # 试听时的人声
var _thumb: Control
var _board: Control
var _status: Label
var _bpm_edit: LineEdit
var _grid_sel: OptionButton
var _history: Array = []
var _future: Array = []
var _drag := {}
var _next_id := 1
var _flash_text := ""
var _flash_until := 0
var _stem_ready := false
var _silent := {}
var _hover := {"lane": -1, "t": 0.0}
var _poll_t := 0.0

var _mono := {}                        # lane -> PackedFloat32Array
var _mono_rate := 44100
var _wave_cache := {}                  # lane -> {"key": String, "cols": PackedVector2Array}
var _thumb_env := PackedVector2Array()
var _thumb_env_cols := 0
var _redraw_queued := false
var _streams := {}                     # lane -> AudioStream（解码结果只留一份）
var _status_text := ""
var _status_live := ""
var _status_t := -1.0
var _tracks_dirty := false
var _history_dirty := false
var _play_snapshot := {}        # 开始播放时的快照；播放中的编辑合并成一步撤销时用它


# ---------------------------------------------------------------- setup

func setup(id: String) -> void:
	song_id = id
	chart = SongLibrary.load_chart(id)
	lanes = (chart.get("lanes", [[], [], []]) as Array).duplicate()
	while lanes.size() < 3:
		lanes.append([])
	for l in 3:
		for n in lanes[l]:
			if not n.has("id"):
				n["id"] = _next_id
			_next_id = maxi(_next_id, int(n["id"]) + 1)
			n["dur"] = float(n.get("dur", 0.25))
			n["type"] = str(n.get("type", "tap"))
		lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	detected = (chart.get("detected", {}) as Dictionary).duplicate(true)
	# 默认不吸附：先按听到/看到的准确位置打点，需要时再手动开网格
	snap_label = str(chart.get("grid", "关闭"))
	if snap_label == "":
		snap_label = "关闭"
	duration = float(chart.get("length", 0.0))
	_build_decoder()
	_build_players()
	if duration <= 0.0:
		_fill_duration()
	_stem_ready = SongLibrary.has_stems(song_id)
	if _stem_ready:
		_apply_stem_tempo(false)
		_load_mono()
	view = TimelineView.new()
	view.duration = duration
	view.bpm = float(chart.get("bpm", 120.0))
	view.span = _default_span()
	view.center_on(0.0, 0.0)
	_build()
	# 预热三条轨的音频流（后台低优先，分几帧做完），第一次打点不会卡
	_prewarm.call_deferred()
	_schedule()


## 在打开后分帧把三条分轨的音频流加载好（ogg 只需十几毫秒，wav 老分轨会更久，分摊到多帧）
func _prewarm() -> void:
	for l in 3:
		if not is_inside_tree():
			return
		_lane_stream(l)
		await get_tree().process_frame


func _fill_duration() -> void:
	var audio := SongLibrary.audio_path(song_id)
	var s: AudioStream = SongImport.load_audio(audio) if audio != "" else null
	duration = s.get_length() if s is AudioStream else 0.0
	chart["length"] = duration


func _build_decoder() -> void:
	_decoder = SongDecode.new()
	_decoder.name = "Decoder"
	add_child(_decoder)


func _build_players() -> void:
	var audio := SongLibrary.audio_path(song_id)
	_player = AudioStreamPlayer.new()
	_player.bus = "Bed"
	add_child(_player)
	if audio != "":
		_player.stream = SongImport.load_audio(audio)
	_scrub = AudioStreamPlayer.new()
	_scrub.bus = "Melody"
	add_child(_scrub)
	# 预热：第一次给播放器设置/播放音频流会触发引擎内部的一次性初始化（实测约 0.5 秒），
	# 在打开标谱器时就吃掉这次开销，避免第一次打点卡一下。
	_scrub.stream = AudioStreamWAV.new()
	_scrub.play(0.0)
	_scrub.stop()
	_scrub.stream = null


## 视窗宽度（兼容旧字段名）
var span: float:
	get:
		return view.span if view != null else 6.0
	set(v):
		if view != null:
			view.span = v


func _load_mono() -> void:
	for l in 3:
		var src := SongLibrary.stem_path(song_id, LANE_STEM[l])
		if src == "":
			continue
		# 画波形优先用 PCM wav：ogg 在无头/无音频设备时解不出帧
		var pcm: Dictionary = {}
		var alt := src.get_basename() + ".wav"
		if src.get_extension() != "wav" and (FileAccess.file_exists(alt) or FileAccess.file_exists(ProjectSettings.globalize_path(alt))):
			pcm = await SongAnalyze.read_pcm_fast(alt, false, _decoder)
		if pcm.is_empty() or (pcm.get("mono", PackedFloat32Array()) as PackedFloat32Array).size() <= 1:
			pcm = await SongAnalyze.read_pcm_fast(src, false, _decoder)
		if pcm.is_empty() or (pcm.get("mono", PackedFloat32Array()) as PackedFloat32Array).size() <= 1:
			continue
		_mono[l] = pcm.get("mono", PackedFloat32Array())
		_mono_rate = int(pcm.get("mono_rate", pcm.get("rate", 44100)))


func _default_span() -> float:
	var beat := 60.0 / maxf(40.0, float(chart.get("bpm", 120.0)))
	return clampf(beat * 8.0, MIN_SPAN, MAX_SPAN)


func _apply_stem_tempo(announce: bool) -> void:
	var info: Variant = SongLibrary.read_json("%s/info.json" % SongLibrary.stems_dir(song_id), {})
	if info is Dictionary and float(info.get("bpm", 0.0)) > 0.0:
		var b: float = float(info["bpm"])
		if absf(b - float(chart.get("bpm", 0.0))) > 0.3 or announce:
			chart["bpm"] = snappedf(b, 0.01)
			if announce:
				_flash("分轨测得 BPM %.2f" % b)
		if _bpm_edit != null:
			_bpm_edit.text = _fmt_num(float(chart["bpm"]))


# ---------------------------------------------------------------- build

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color("131020")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 18
	col.offset_right = -18
	col.offset_top = 14
	col.offset_bottom = -14
	col.add_theme_constant_override("separation", 10)
	add_child(col)

	col.add_child(_top_bar())
	col.add_child(_status_bar())

	_thumb = Control.new()
	_thumb.custom_minimum_size = Vector2(0, 56)
	_thumb.mouse_filter = Control.MOUSE_FILTER_STOP
	_thumb.draw.connect(_draw_thumb)
	_thumb.gui_input.connect(_on_thumb_input)
	col.add_child(_thumb)

	_board = Control.new()
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.mouse_filter = Control.MOUSE_FILTER_STOP
	_board.focus_mode = Control.FOCUS_ALL
	_board.draw.connect(_draw_board)
	_board.gui_input.connect(_on_board_input)
	_board.mouse_exited.connect(func():
		_hover = {"lane": -1, "t": 0.0}
		_schedule())
	col.add_child(_board)

	col.add_child(_bottom_bar())
	_board.grab_focus()
	_schedule()


func _label(text: String, px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", G.font("cn"))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, cb: Callable, big: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	b.add_theme_font_override("font", G.font("cn"))
	b.add_theme_font_size_override("font_size", 22 if big else 19)
	var s := StyleBoxFlat.new()
	s.bg_color = Color("F2E9D8")
	s.border_color = Color("0E0C16")
	s.set_border_width_all(2)
	for c in ["top_left", "top_right", "bottom_left", "bottom_right"]:
		s.set("corner_radius_" + c, 6)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 9
	s.content_margin_bottom = 9
	b.add_theme_stylebox_override("normal", s)
	var h := s.duplicate() as StyleBoxFlat
	h.bg_color = Color("FFD84A")
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_color_override("font_color", Color("0E0C16"))
	return b


func _top_bar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.add_child(_label("标谱 · %s" % str(chart.get("title", song_id)), FS_TITLE, G.PAPER))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	row.add_child(_label("BPM", FS_LABEL, G.GRAY))
	_bpm_edit = LineEdit.new()
	_bpm_edit.text = _fmt_num(float(chart.get("bpm", 120.0)))
	_bpm_edit.custom_minimum_size = Vector2(110, 0)
	_bpm_edit.add_theme_font_override("font", G.font("num"))
	_bpm_edit.add_theme_font_size_override("font_size", 28)
	_bpm_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bpm_edit.tooltip_text = "自动分析的 BPM 常不准；格子和小节线以这里为准"
	_bpm_edit.text_submitted.connect(func(s): _set_bpm(s))
	_bpm_edit.focus_exited.connect(func(): _set_bpm(_bpm_edit.text))
	row.add_child(_bpm_edit)
	row.add_child(_button("测速", _measure_bpm))

	row.add_child(_label("吸附", FS_LABEL, G.GRAY))
	_grid_sel = OptionButton.new()
	_grid_sel.focus_mode = Control.FOCUS_NONE
	_grid_sel.add_theme_font_override("font", G.font("cn"))
	_grid_sel.add_theme_font_size_override("font_size", 20)
	for name in ["关闭", "1/4", "1/8", "1/16", "三连"]:
		_grid_sel.add_item(name)
		_grid_sel.set_item_metadata(_grid_sel.item_count - 1, name)
	_grid_sel.focus_mode = Control.FOCUS_NONE
	_grid_sel.select(maxi(0, ["关闭", "1/4", "1/8", "1/16", "三连"].find(snap_label)))
	_grid_sel.item_selected.connect(func(i):
		snap_label = str(_grid_sel.get_item_metadata(i))
		_wave_cache.clear()
		_tracks_dirty = true
		_flash("吸附：%s" % snap_label))
	row.add_child(_grid_sel)

	row.add_child(_button("保存", _save))
	row.add_child(_button("试玩", _playtest))
	row.add_child(_button("返回", _back))
	return row


func _status_bar() -> Control:
	_status = _label("", FS_STATUS, G.PAPER)
	_status.custom_minimum_size = Vector2(0, 36)
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return _status


func _bottom_bar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_button("▶ / ⏸   空格", toggle_play, true))
	row.add_child(_button("◀◀", func(): seek(current_time() - 5.0)))
	row.add_child(_button("▶▶", func(): seek(current_time() + 5.0)))
	for sp in [["0.5x", 0.5], ["1x", 1.0], ["2x", 2.0]]:
		row.add_child(_button(sp[0], func(): speed = sp[1]; _flash("速度 %sx" % sp[0])))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	for spec in [["删除选中", _delete_selection], ["对齐节拍", _snap], ["转长按", _to_hold],
			["转点击", _to_tap], ["撤销", _undo], ["重做", _redo]]:
		row.add_child(_button(spec[0], spec[1]))
	return row


# ---------------------------------------------------------------- geometry

func _view_t0() -> float:
	return view.view_start()


func _x_of(time: float, w: float) -> float:
	return view.x_of(time, w)


func _time_at(x: float, w: float) -> float:
	return view.time_at(x, w)


## 子轨在一行里占的高度；每条乐器轨切成 SUB_TRACKS.size() 条
func _sub_h() -> float:
	return LANE_H / float(SUB_TRACKS.size())


func _note_row(n: Dictionary) -> int:
	return clampi(int(n.get("sub", 0)), 0, SUB_TRACKS.size() - 1)


## 屏幕 y → (乐器轨, 子轨)。hit 阈值已经包含在 _lane_at 里。
func _sub_at(y: float) -> Vector2i:
	var l := _lane_at(y)
	if l < 0:
		return Vector2i(-1, 0)
	var top := l * (LANE_H + ROW_GAP) + RULER_H
	var s := clampi(int((y - top) / _sub_h()), 0, SUB_TRACKS.size() - 1)
	if y < top:
		s = 0
	return Vector2i(l, s)


func _sub_mid(l: int, s: int) -> float:
	return l * (LANE_H + ROW_GAP) + RULER_H + (s + 0.5) * _sub_h()


func _lane_rect(l: int, sz: Vector2) -> Rect2:
	return Rect2(0, l * (LANE_H + ROW_GAP), sz.x, LANE_H)


func _lane_at(y: float) -> int:
	for l in 3:
		var r := _lane_rect(l, _board.size)
		if y >= r.position.y and y < r.end.y:
			return l
	return -1


## 重画合并：用 0 秒 Timer 推迟到本帧绘制前，连续调用只画一次（等价于 call_deferred 且不会叠加计时器）
func _schedule() -> void:
	if _redraw_queued:
		return
	_redraw_queued = true
	# 用 process_frame 而不是 0 秒 Timer：Timer 是带树节点的单例，每帧新建会拖慢整个帧
	get_tree().process_frame.connect(_set_draw, ConnectFlags.CONNECT_ONE_SHOT)


func _set_draw() -> void:
	_redraw_queued = false
	if _board != null:
		_board.queue_redraw()
	if _thumb != null:
		_thumb.queue_redraw()


# ---------------------------------------------------------------- 概览条

func _draw_thumb() -> void:
	var sz := _thumb.size
	var c := _thumb
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color("1C1830"))
	if duration <= 0.0 or sz.x < 4.0:
		return
	var cols := int(sz.x)
	var mid := sz.y * 0.5
	if _thumb_env.size() != cols:
		var mono: PackedFloat32Array = _mono.get(0, PackedFloat32Array())
		for l in [1, 2]:
			if mono.is_empty() and _mono.has(l):
				mono = _mono[l]
		_thumb_env = _envelope(mono, cols) if not mono.is_empty() else PackedVector2Array()
		_thumb_env_cols = cols
	if not _thumb_env.is_empty():
		var amp := sz.y * 0.42
		for i in _thumb_env.size():
			var e := _thumb_env[i]
			c.draw_line(Vector2(i + 0.5, mid - e.y * amp), Vector2(i + 0.5, mid - e.x * amp), Color(1, 1, 1, 0.32))
	else:
		c.draw_string(G.font("cn"), Vector2(12, mid + 7), "无波形（导入后等待分轨）", HORIZONTAL_ALIGNMENT_LEFT, -1, FS_SMALL, G.GRAY)
	var x0 := sz.x * clampf(_view_t0() / duration, 0.0, 1.0)
	var x1 := sz.x * clampf((_view_t0() + span) / duration, 0.0, 1.0)
	c.draw_rect(Rect2(x0, 0, maxf(4.0, x1 - x0), sz.y), Color(0.29, 0.82, 1.0, 0.18))
	c.draw_rect(Rect2(x0, 0, maxf(4.0, x1 - x0), sz.y), Color(0.29, 0.82, 1.0, 0.9), false, 2.0)
	var ph := sz.x * clampf(current_time() / duration, 0.0, 1.0)
	c.draw_line(Vector2(ph, 0), Vector2(ph, sz.y), G.GOLD, 3.0)


func _on_thumb_input(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton) or not ev.pressed or duration <= 0.0:
		return
	if ev.button_index != MOUSE_BUTTON_LEFT:
		return
	var x := clampf(ev.position.x / maxf(1.0, _thumb.size.x), 0.0, 1.0) * duration
	seek(x)


# ---------------------------------------------------------------- 泳道绘制

func _draw_board() -> void:
	var sz := _board.size
	var c := _board
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color("131020"))
	if duration <= 0.0:
		return
	for l in 3:
		_draw_lane(l, c, sz)
	_draw_hover(c, sz)


func _draw_lane(l: int, c: Control, sz: Vector2) -> void:
	var r := _lane_rect(l, sz)
	var col: Color = LANE_COLORS[l]
	var font := G.font("cn")
	var active := l == lane
	var silent := bool(_silent.get(l, false))

	var base := Color(1, 1, 1, 0.07 if active else 0.035)
	if silent:
		base = Color(0.35, 0.35, 0.4, 0.06)
	c.draw_rect(r, base)
	c.draw_rect(Rect2(r.position, Vector2(r.size.x, 3)), col if active else Color(col, 0.35))

	var head := Rect2(r.position, Vector2(HEAD_W, r.size.y))
	c.draw_rect(head, Color("1C1830") if active else Color("181528"))
	c.draw_string(font, Vector2(18, r.position.y + 50), "%s  %s" % [LANE_ICONS[l], LANE_NAMES[l]],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 30, col)
	c.draw_string(font, Vector2(18, r.position.y + 86), "按 %s 打点 · 右键新建" % OS.get_keycode_string(ACTION_KEYS[sub]),
		HORIZONTAL_ALIGNMENT_LEFT, -1, FS_SMALL - 2, Color(1, 1, 1, 0.6))
	for si in SUB_TRACKS.size():
		var sy := r.position.y + RULER_H + si * _sub_h()
		var cur := l == lane and si == sub
		# 子轨标签放到右侧时间区最左边，不和轨头的名称/静音按钮打架
		c.draw_string(font, Vector2(HEAD_W + 8, sy + _sub_h() * 0.5 + 6),
			"%s · %s" % [SUB_TRACKS[si], OS.get_keycode_string(ACTION_KEYS[si])],
			HORIZONTAL_ALIGNMENT_LEFT, -1, FS_SMALL - 5, G.GOLD if cur else Color(1, 1, 1, 0.38))
	var cand := (detected.get(LANE_STEM[l], []) as Array).size()
	c.draw_string(font, Vector2(18, r.position.y + 118), "候选 %d   已标 %d" % [cand, lanes[l].size()],
		HORIZONTAL_ALIGNMENT_LEFT, -1, FS_SMALL, Color(1, 1, 1, 0.55))
	var mb := Rect2(r.position.x + 18, r.end.y - 50, 96, 38)
	c.draw_rect(mb, Color(1, 1, 1, 0.45) if silent else Color(1, 1, 1, 0.12))
	c.draw_string(font, mb.position + Vector2(20, 28), "静音中" if silent else "发声",
		HORIZONTAL_ALIGNMENT_LEFT, -1, FS_LABEL - 2, G.PAPER)
	var warn := _lane_warn(l)
	if warn > 0:
		c.draw_string(font, Vector2(r.position.x + 132, r.end.y - 23), "⚠ %d" % warn,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FS_LABEL, Color(1, 0.8, 0.2))

	var area := Rect2(HEAD_W, r.position.y, sz.x - HEAD_W, r.size.y)
	c.draw_rect(area, Color("0E0C18"))
	c.draw_rect(area, Color(col, 0.25), false, 1.0)

	_draw_ruler(c, area, font)
	_draw_wave(c, l, area)
	_draw_candidates(c, l, area)
	_draw_notes(c, l, area)
	_draw_playhead(c, area)


func _draw_ruler(c: Control, area: Rect2, font: Font) -> void:
	var bpm := maxf(40.0, float(chart.get("bpm", 120.0)))
	var beat := 60.0 / bpm
	var bar := beat * 4.0
	var t0 := _view_t0()
	c.draw_rect(Rect2(area.position, Vector2(area.size.x, RULER_H)), Color(0.08, 0.07, 0.14))
	var b := floorf(t0 / bar) * bar
	var guard := 0
	while b <= t0 + span + bar and guard < 2000:
		guard += 1
		var x := _x_of(b, _board.size.x)
		if x >= HEAD_W - 2 and x <= area.end.x and b >= -0.001:
			c.draw_string(font, Vector2(x + 8, area.position.y + 28), "%d" % (int(round(b / bar)) + 1),
				HORIZONTAL_ALIGNMENT_LEFT, -1, FS_SMALL, G.GOLD)
			c.draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), Color(1, 1, 1, 0.10), 1.0)
			for q in range(1, 4):
				var bx := _x_of(b + q * beat, _board.size.x)
				if bx >= HEAD_W - 2 and bx <= area.end.x:
					c.draw_line(Vector2(bx, area.position.y), Vector2(bx, area.end.y), Color(1, 1, 1, 0.04), 1.0)
					c.draw_line(Vector2(bx, area.position.y + RULER_H - 10), Vector2(bx, area.position.y + RULER_H), Color(1, 1, 1, 0.25), 2.0)
		b += bar


func _draw_wave(c: Control, l: int, area: Rect2) -> void:
	var top := area.position.y + RULER_H
	var h := area.end.y - top
	if h <= 4.0:
		return
	var cols := int(area.size.x)
	var key := "%d|%d|%.3f|%d" % [l, _mono_rate, _view_t0(), cols]
	var cache: Dictionary = _wave_cache.get(l, {})
	if cache.get("key", "") != key:
		var mono: PackedFloat32Array = _mono.get(l, PackedFloat32Array())
		if mono.is_empty():
			return
		var t0 := _view_t0()
		var a := int(t0 * _mono_rate)
		var b := int((t0 + span) * _mono_rate)
		var n := mono.size()
		if a >= n or b <= a:
			return
		var env := PackedVector2Array()
		env.resize(cols)
		var step := maxf(1.0, float(b - a) / float(cols))
		for i in cols:
			var s0 := int(a + i * step)
			var s1 := mini(n, int(a + (i + 1) * step))
			var lo := 0.0
			var hi := 0.0
			var stride := maxi(1, (s1 - s0) / 24)
			var k := s0
			while k < s1:
				var v := mono[k]
				if v < lo:
					lo = v
				elif v > hi:
					hi = v
				k += stride
			env[i] = Vector2(lo, hi)
		cache = {"key": key, "cols": env}
		_wave_cache[l] = cache
	var env: PackedVector2Array = cache["cols"]
	var mid := top + h * 0.5
	var amp := h * 0.46
	var col: Color = LANE_COLORS[l]
	col.a = 0.34
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	upper.resize(env.size())
	lower.resize(env.size())
	for i in env.size():
		var x := area.position.x + i + 0.5
		upper[i] = Vector2(x, mid - env[i].y * amp)
		lower[i] = Vector2(x, mid - env[i].x * amp)
	c.draw_polyline(upper, col, 1.2)
	c.draw_polyline(lower, col, 1.2)
	c.draw_line(Vector2(area.position.x, mid), Vector2(area.end.x, mid), Color(1, 1, 1, 0.05), 1.0)


func _draw_candidates(c: Control, l: int, area: Rect2) -> void:
	var col: Color = LANE_COLORS[l]
	var mid := area.position.y + RULER_H + (area.end.y - area.position.y - RULER_H) * 0.5
	var t0 := _view_t0()
	var t1 := t0 + span
	var w := _board.size.x
	# 候选点只画在当前子轨上，免得三条子轨叠在一起看不清
	mid = area.position.y + RULER_H + (sub + 0.5) * _sub_h()
	for d in (detected.get(LANE_STEM[l], []) as Array):
		var dt := float(d.get("t", -1.0))
		if dt < t0 - 0.05 or dt > t1 + 0.05:
			continue
		var x := _x_of(dt, w)
		if x < HEAD_W or x > area.end.x:
			continue
		var strength := float(d.get("strength", 0.5))
		var hh := minf(_sub_h() - 8.0, 20.0 + 14.0 * strength)
		c.draw_line(Vector2(x, mid - hh * 0.5), Vector2(x, mid + hh * 0.5), Color(col, 0.30 + 0.4 * strength), 3.0)


func _draw_notes(c: Control, l: int, area: Rect2) -> void:
	var t0 := _view_t0()
	var t1 := t0 + span
	var arr: Array = lanes[l]
	var w := _board.size.x
	var lane_mid := area.position.y + RULER_H + (area.end.y - area.position.y - RULER_H) * 0.5
	# 子轨分隔线
	for si in range(1, SUB_TRACKS.size()):
		var y := area.position.y + RULER_H + si * _sub_h()
		c.draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.04), 1.0)
	# 二分找视窗内第一个还没结束的音符
	var lo := 0
	var hi := arr.size()
	while lo < hi:
		var m := (lo + hi) / 2
		if float(arr[m]["t"]) + float(arr[m].get("dur", 0.25)) < t0:
			lo = m + 1
		else:
			hi = m
	var i := lo
	while i < arr.size():
		var e: Dictionary = arr[i]
		var nt := float(e["t"])
		if nt > t1 + 0.5:
			break
		var is_hold: bool = str(e.get("type", "tap")) == "hold"
		var x := _x_of(nt, w)
		var x2 := _x_of(nt + float(e.get("dur", 0.25)), w) if is_hold else x + 22.0
		if x2 < HEAD_W - 20.0 or x > area.end.x + 20.0:
			i += 1
			continue
		var mid := _sub_mid(l, _note_row(e))
		var rx := maxf(x, HEAD_W)
		var rw := maxf(16.0, x2 - rx)
		var hgt := maxf(12.0, _sub_h() - 14.0) if is_hold else maxf(14.0, _sub_h() - 10.0)
		var sel := selection.has(e)
		var cm: Color = Color.WHITE if sel else LANE_COLORS[l]
		var rect := Rect2(rx, mid - hgt * 0.5, rw, hgt)
		c.draw_rect(rect, cm)
		c.draw_rect(Rect2(rx, mid - hgt * 0.5, 4, hgt), Color(1, 1, 1, 1.0))
		if is_hold:
			c.draw_rect(Rect2(rx + rw - 10, mid - hgt * 0.25, 10, hgt * 0.5), Color(1, 1, 1, 0.85))
		# 动作标记：子轨 1/2/3 分别画 1/2/3 个白点，对应不同硬件输入
		c.draw_circle(Vector2(rx + rw * 0.5, mid), 3.0, Color(0, 0, 0, 0.45))
		for k in _note_row(e) + 1:
			c.draw_circle(Vector2(rx + 8 + k * 7, mid + hgt * 0.5 + 6), 2.5, Color(1, 1, 1, 0.55))
		if sel:
			c.draw_rect(rect.grow(3), Color.WHITE, false, 3.0)
		i += 1
	# 当前子轨高亮（在该乐器轨上）
	var hy := area.position.y + RULER_H + sub * _sub_h()
	c.draw_rect(Rect2(area.position.x, hy, area.size.x, _sub_h()), Color(1, 1, 1, 0.05))
	c.draw_line(Vector2(area.position.x, hy), Vector2(area.end.x, hy), Color(1, 1, 1, 0.18), 1.0)


func _draw_playhead(c: Control, area: Rect2) -> void:
	var x := _x_of(current_time(), _board.size.x)
	if x < HEAD_W - 2 or x > area.end.x:
		return
	c.draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), Color(0.29, 0.82, 1.0), 3.0)
	c.draw_colored_polygon(PackedVector2Array([
		Vector2(x - 8, area.position.y), Vector2(x + 8, area.position.y), Vector2(x, area.position.y + 12)]),
		Color(0.29, 0.82, 1.0))


func _draw_hover(c: Control, sz: Vector2) -> void:
	if int(_hover["lane"]) < 0:
		return
	var x := _x_of(float(_hover["t"]), sz.x)
	if x < HEAD_W:
		return
	c.draw_line(Vector2(x, 0), Vector2(x, sz.y), Color(1, 1, 1, 0.18), 1.0)
	var bpm := maxf(40.0, float(chart.get("bpm", 120.0)))
	var beat := 60.0 / bpm
	var ht := float(_hover["t"])
	var txt := "%s   第 %d 小节 · 第 %.2f 拍" % [_fmt(ht), int(ht / (beat * 4.0)) + 1, fmod(ht / beat, 4.0) + 1.0]
	var tw := G.font("cn").get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, FS_STATUS).x + 24
	var bx := clampf(x + 8, HEAD_W, maxf(HEAD_W, sz.x - tw))
	c.draw_rect(Rect2(bx, 2, tw, 36), Color(0, 0, 0, 0.8))
	c.draw_string(G.font("cn"), Vector2(bx + 12, 28), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, FS_STATUS, G.PAPER)


# ---------------------------------------------------------------- 交互：泳道

func _on_board_input(ev: InputEvent) -> void:
	var sz := _board.size
	if sz.x <= HEAD_W + 8.0:
		return
	if ev is InputEventMouseMotion:
		if _drag.is_empty():
			_hover = {"lane": _lane_at(ev.position.y), "t": _time_at(ev.position.x, sz.x) if ev.position.x >= HEAD_W else 0.0}
			_schedule()
		else:
			_on_drag_motion(ev.position, sz, ev.alt_pressed, ev.shift_pressed)
		return
	if not (ev is InputEventMouseButton):
		return
	if not ev.pressed:
		if ev.button_index == MOUSE_BUTTON_LEFT or ev.button_index == MOUSE_BUTTON_RIGHT:
			_on_release(ev, sz)
		return
	match ev.button_index:
		MOUSE_BUTTON_LEFT:
			_board.grab_focus()
			_on_left_press(ev, sz)
		MOUSE_BUTTON_RIGHT:
			_board.grab_focus()
			_on_right_press(ev, sz)
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			_on_wheel(ev, sz)


# 左键语义（像剪映）：
#   点在音符上      → 拖动它（左右改时间，上下换子轨；Shift 纵向换乐器轨）
#   点在时间轴空白  → 拖动 = 左右平移整个时间窗；不拖只点 = 把点中的时间挪到蓝线位置
# 右键语义：
#   点在音符上 → 删除；点在空白 → 在那一格的当前子轨新建一个 tap
func _on_left_press(ev: InputEventMouseButton, sz: Vector2) -> void:
	var p := ev.position
	var cell := _sub_at(p.y)
	if cell.x < 0:
		return
	var l := cell.x
	if p.x < HEAD_W:
		# 轨头：点静音按钮切换，否则选这条轨
		var r := _lane_rect(l, sz)
		var mb := Rect2(r.position.x + 18, r.end.y - 50, 96, 38)
		if mb.has_point(p):
			_silent[l] = not bool(_silent.get(l, false))
			_tracks_dirty = true
			_flash("%s %s" % [LANE_SHORT[l], "静音" if _silent[l] else "恢复发声"])
			_schedule()
		else:
			lane = l
			sub = cell.y
			_tracks_dirty = true
			_flash("当前：%s · %s" % [LANE_SHORT[l], SUB_TRACKS[sub]])
			_schedule()
		return
	var tt := _time_at(p.x, sz.x)
	var hit := _note_at(l, cell.y, p.x, sz)
	if ev.double_click:
		_push_history()
		if not hit.is_empty():
			var is_hold: bool = str(hit.get("type", "tap")) == "hold"
			hit["type"] = "tap" if is_hold else "hold"
			hit["dur"] = 0.25 if is_hold else maxf(_grid_seconds() * 2.0, float(hit.get("dur", 0.25)))
			_tracks_dirty = true
		_schedule()
		return
	if not hit.is_empty():
		lane = l
		sub = _note_row(hit)
		if ev.shift_pressed or ev.ctrl_pressed:
			if selection.has(hit):
				selection.erase(hit)
			else:
				selection[hit] = true
		elif not selection.has(hit):
			selection = {hit: true}
		_tracks_dirty = true
		_push_history()
		_drag = {"kind": "note", "x0": p.x, "y0": p.y, "orig": _drag_orig(selection), "moved": false}
		_schedule()
		return
	# 空白：拖动 = 平移时间窗，单击 = 修正可见时间条（把点中的时间放到蓝线）
	_drag = {"kind": "pan", "x0": p.x, "y0": p.y, "scroll0": view.scroll, "moved": false, "t0": tt}


func _on_right_press(ev: InputEventMouseButton, sz: Vector2) -> void:
	var p := ev.position
	var cell := _sub_at(p.y)
	if cell.x < 0 or p.x < HEAD_W:
		return
	lane = cell.x
	sub = cell.y
	var hit := _note_at(cell.x, cell.y, p.x, sz)
	if not hit.is_empty():
		_push_history()
		_delete_note(hit)
		_tracks_dirty = true
		_schedule()
		return
	_add_note(cell.x, _time_at(p.x, sz.x), cell.y, not ev.alt_pressed)


func _drag_orig(sel: Dictionary) -> Array:
	var out := []
	for e in sel:
		for l in 3:
			if lanes[l].has(e):
				out.append({"note": e, "lane": l, "t": float(e["t"]), "dur": float(e.get("dur", 0.25)),
					"sub": _note_row(e)})
				break
	return out


func _on_drag_motion(p: Vector2, sz: Vector2, alt: bool = false, shift: bool = false) -> void:
	var d := _drag
	var dx := p.x - float(d["x0"])
	var dy := p.y - float(d["y0"])
	if not d.get("moved", false) and (absf(dx) > DRAG_PX or absf(dy) > DRAG_PX):
		d["moved"] = true
	var snap := not (alt or Input.is_key_pressed(KEY_ALT))
	match str(d.get("kind", "")):
		"pan":
			if d.get("moved", false):
				# 平移：内容跟着鼠标走（像剪映）。参数可调。
				var dt: float = -dx / view.px_per_sec(sz.x) * PAN_SPEED
				view.pan_to(float(d["scroll0"]) + dt)
				t = view.anchor()
				_hover = {"lane": -1, "t": t}
				_schedule()
		"note":
			var dt: float = dx / view.px_per_sec(sz.x)
			var cell_now := _sub_at(p.y)
			var cell0 := _sub_at(float(d["y0"]))
			var drow := 0
			var dlane := 0
			if cell_now.x >= 0 and cell0.x >= 0:
				if shift:
					dlane = cell_now.x - cell0.x
				else:
					drow = cell_now.y - cell0.y
			for o in d["orig"]:
				var e: Dictionary = o["note"]
				var target_l := clampi(int(o["lane"]) + dlane, 0, 2)
				if target_l != int(o["lane"]):
					lanes[int(o["lane"])].erase(e)
					lanes[target_l].append(e)
					lanes[target_l].sort_custom(func(a, b): return a["t"] < b["t"])
					o["lane"] = target_l
				e["t"] = _snap_time(float(o["t"]) + dt, snap)
				e["sub"] = clampi(int(o["sub"]) + drow, 0, SUB_TRACKS.size() - 1)
			_hover = {"lane": cell_now.x, "t": _time_at(p.x, sz.x)}
			_tracks_dirty = true
			_schedule()


func _on_release(ev: InputEventMouseButton, sz: Vector2) -> void:
	var d := _drag
	_drag = {}
	if d.is_empty():
		return
	var moved: bool = d.get("moved", false)
	match str(d.get("kind", "")):
		"pan":
			if moved:
				# 松手后如果还在播放，保持用户挪出来的偏移，不跳回播放头
				if playing:
					view.drag_offset = view.play_time - view.scroll - view.span * view.lead
				_flash("视窗 %s – %s 秒" % [_fmt(view.view_start()), _fmt(view.view_end())])
			else:
				# 单击：把点中的时间挪到蓝线（不改变缩放）
				var tt := _time_at(ev.position.x, sz.x)
				view.center_on(tt, view.lead if playing else 0.5)
				t = view.anchor()
				_flash("时间条对齐到 %s" % _fmt(tt))
		"note":
			if moved:
				for l in 3:
					lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
				_tracks_dirty = true
	_refresh_status()
	_schedule()


## 命中测试：在该乐器轨的「点击所在子轨 ±1」里找最近音符（容差按像素）
func _note_at(l: int, s: int, x: float, sz: Vector2) -> Dictionary:
	var best := {}
	var best_d := 14.0
	var tt := _time_at(x, sz.x)
	for e in lanes[l]:
		var row := _note_row(e)
		if absi(row - s) > 1:
			continue
		var d := 0.0
		if str(e.get("type", "tap")) == "hold":
			var end := _x_of(float(e["t"]) + float(e.get("dur", 0.25)), sz.x)
			var x0 := _x_of(float(e["t"]), sz.x)
			d = 0.0 if (x >= x0 - 4.0 and x <= end + 4.0) else minf(absf(x - x0), absf(x - end))
		else:
			d = absf(_x_of(float(e["t"]), sz.x) - x)
		if d < best_d:
			best_d = d
			best = e
	return best


func _on_wheel(ev: InputEventMouseButton, sz: Vector2) -> void:
	var factor := 0.8 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else 1.25
	var x := clampf(ev.position.x, HEAD_W, sz.x)
	var under := _time_at(x, sz.x)
	var rel := clampf((x - HEAD_W) / maxf(1.0, sz.x - HEAD_W), 0.0, 1.0)
	view.zoom_at(under, rel, factor)
	if not playing:
		t = view.anchor()
	_wave_cache.clear()
	_refresh_status()
	_schedule()


func _note_at_time(l: int, at: float, s: int = -1) -> Dictionary:
	var tol := 18.0 / maxf(1.0, _board.size.x - HEAD_W) * span
	for e in lanes[l]:
		if s >= 0 and _note_row(e) != s:
			continue
		if str(e.get("type", "tap")) == "hold":
			var end := float(e["t"]) + float(e.get("dur", 0.25))
			if at >= float(e["t"]) - tol and at <= end + tol:
				return e
		elif absf(float(e["t"]) - at) <= tol:
			return e
	return {}


# ---------------------------------------------------------------- 编辑

func _grid_seconds() -> float:
	var beat := 60.0 / maxf(40.0, float(chart.get("bpm", 120.0)))
	match snap_label:
		"1/4": return beat
		"1/8": return beat / 2.0
		"1/16": return beat / 4.0
		"三连": return beat / 3.0
	return beat / 2.0


## 点击/拖动的落点。默认不吸附：标记点就落在点击时的位置，和画面上的蓝线对齐。
## 选了吸附才会取整到节拍网格；若网格附近有检音候选，只取误差更小的那一个。
func _snap_time(at: float, use_snap: bool = true) -> float:
	if not use_snap or snap_label == "关闭":
		return snappedf(clampf(at, 0.0, duration), 0.001)
	var g := _grid_seconds()
	if g <= 0.0:
		return snappedf(clampf(at, 0.0, duration), 0.001)
	var s := snappedf(at / g, 1.0) * g
	var best := s
	var best_d := absf(s - at)
	for l in 3:
		for d in (detected.get(LANE_STEM[l], []) as Array):
			var dt := float(d.get("t", 0.0))
			# 候选点必须比网格更接近点击位置，且误差不超过 1/4 格
			if absf(dt - at) < best_d and absf(dt - at) < g * 0.25:
				best_d = absf(dt - at)
				best = dt
	return snappedf(clampf(best, 0.0, duration), 0.001)


func _push_history() -> void:
	# 播放中打点时不做整份快照：快照是一次深拷贝，几百个音符叠起来就是几百 ms 的卡顿。
	# 先只记「脏」，停下来后再补一份完整快照（撤销粒度变成一整段播放，足够用）。
	if playing:
		_history_dirty = true
		_future.clear()
		return
	_history.append(_snapshot())
	if _history.size() > 200:
		_history.pop_front()
	_future.clear()


func _snapshot() -> Dictionary:
	# 只复制音符本身，不再复制 detected（候选点由分轨生成，编辑过程中不会变）
	return {"lanes": lanes.duplicate(true),
		"ids": selection.keys().map(func(e): return int(e.get("id", -1)))}


func _restore(snap: Dictionary) -> void:
	_tracks_dirty = true
	lanes = (snap["lanes"] as Array).duplicate(true)
	selection = {}
	var ids: Array = snap.get("ids", [])
	_next_id = 1
	for l in 3:
		for n in lanes[l]:
			_next_id = maxi(_next_id, int(n.get("id", 0)) + 1)
			if ids.has(int(n.get("id", -1))):
				selection[n] = true


func _undo() -> void:
	if _history.is_empty():
		_flash("没有可撤销的操作")
		return
	_future.append(_snapshot())
	_restore(_history.pop_back())
	_schedule()


func _redo() -> void:
	if _future.is_empty():
		_flash("没有可重做的操作")
		return
	_history.append(_snapshot())
	_restore(_future.pop_back())
	_schedule()


func _add_note(l: int, at: float, s: int = -1, use_snap: bool = true) -> void:
	_push_history()
	if s < 0:
		s = sub
	var n := {"t": _snap_time(at, use_snap), "dur": 0.25, "type": "tap", "id": _next_id,
		"sub": clampi(s, 0, SUB_TRACKS.size() - 1), "lane": l}
	_next_id += 1
	lanes[l].append(n)
	lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	selection = {n: true}
	_tracks_dirty = true
	_preview(l, float(n["t"]))
	_schedule()


func _delete_selection() -> void:
	_tracks_dirty = true
	if selection.is_empty():
		_flash("没有选中音符（点一下音符再删）")
		return
	_push_history()
	var doomed := selection.keys()
	for l in 3:
		lanes[l] = lanes[l].filter(func(n): return not doomed.has(n))
	selection = {}
	_schedule()


func _delete_note(n: Dictionary) -> bool:
	for l in 3:
		var idx: int = lanes[l].find(n)
		if idx >= 0:
			lanes[l].remove_at(idx)
			selection.erase(n)
			return true
	return false


func _snap() -> void:
	_tracks_dirty = true
	if selection.is_empty():
		return
	_push_history()
	for e in selection:
		e["t"] = _snap_time(float(e["t"]), true)
	for l in 3:
		lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	_flash("已对齐到 %s" % snap_label)
	_schedule()


func _to_hold() -> void:
	_tracks_dirty = true
	if selection.is_empty():
		return
	_push_history()
	for e in selection:
		e["type"] = "hold"
		e["dur"] = maxf(float(e.get("dur", 0.25)), _grid_seconds() * 2.0)
	_schedule()


func _to_tap() -> void:
	_tracks_dirty = true
	if selection.is_empty():
		return
	_push_history()
	for e in selection:
		e["type"] = "tap"
		e["dur"] = 0.25
	_schedule()


func _lane_warn(l: int) -> int:
	var n := 0
	var arr: Array = lanes[l]
	for i in range(1, arr.size()):
		if absf(float(arr[i]["t"]) - float(arr[i - 1]["t"])) < 0.03:
			n += 1
	return n


# ---------------------------------------------------------------- 播放

func toggle_play() -> void:
	if playing:
		pause()
	else:
		play()


func play() -> void:
	if _player == null or _player.stream == null:
		_flash("没有音频，无法播放")
		return
	if _play_snapshot.is_empty():
		_play_snapshot = _snapshot()
	_player.pitch_scale = speed
	_player.play(t)
	playing = true
	view.follow(t)
	_schedule()


func pause() -> void:
	if playing:
		t = current_time()
	if _player != null:
		_player.stop()
	playing = false
	view.unfollow(t)
	_commit_history()
	_schedule()


## 播放中累积的编辑合并成一步撤销
func _commit_history() -> void:
	if not _history_dirty:
		return
	_history_dirty = false
	if not _play_snapshot.is_empty():
		_history.append(_play_snapshot)
		if _history.size() > 60:
			_history.pop_front()
		_play_snapshot = {}


func current_time() -> float:
	if playing and _player != null:
		return maxf(0.0, _player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency())
	return t


func seek(sec: float) -> void:
	var was := playing
	if _player != null:
		_player.stop()
	t = clampf(sec, 0.0, maxf(0.0, duration - 0.02))
	if was and _player != null:
		_player.pitch_scale = speed
		_player.play(t)
		view.follow(t)
	else:
		view.center_on(t, 0.5)
	_schedule()


func _process(dt: float) -> void:
	if duration <= 0.0:
		return
	if playing and _player != null:
		var now := current_time()
		if loop.x >= 0.0 and now >= loop.y:
			seek(loop.x)
		elif now >= duration - 0.05:
			_player.stop()
			playing = false
			t = duration
			view.unfollow(t)
		else:
			t = now
			# 时间窗每帧跟随播放头；拖动平移时 view.drag_offset 会抵消，画面不抖
			view.set_width(_board.size.x if _board != null else 1000.0)
			view.tick(now)
		_schedule()
	_poll_t += dt
	if _poll_t > 0.8:
		_poll_t = 0.0
		_check_stems()
	_refresh_status()


func _check_stems() -> void:
	if _stem_ready or song_id == "":
		return
	SongSeparate.poll(song_id)
	var st: Dictionary = SongSeparate.status(song_id)
	if st["state"] == "done":
		_stem_ready = true
		_apply_stem_tempo(true)
		await _load_mono()
		_streams.clear()
		_wave_cache.clear()
		_thumb_env = PackedVector2Array()
		if (detected.get("drums", []) as Array).is_empty():
			detected = await SongDetect.detect_stems(song_id, _decoder)
			chart["detected"] = detected
		_flash("分轨就绪：按轨试听 + 自动候选已生成")
		_schedule()
	elif st["state"] == "idle":
		SongSeparate.start_async(song_id)


func _refresh_status() -> void:
	if _status == null:
		return
	var now := current_time()
	var beat := 60.0 / maxf(40.0, float(chart.get("bpm", 120.0)))
	var new_t := snappedf(now, 0.01)
	if absf(new_t - _status_t) > 0.005 or _tracks_dirty:
		_status_t = new_t
		_tracks_dirty = false
		_status_live = "%s / %s    第 %d 小节 · 第 %.2f 拍    视窗 %ss    %sx    选中 %d" % [
			_fmt(now), _fmt(duration), int(now / (beat * 4.0)) + 1, fmod(now / beat, 4.0) + 1.0,
			_str_span(), str(speed), selection.size()]
	var txt := _status_live
	var sep := _sep_text()
	if sep != "":
		txt += "    · " + sep
	var flash := Time.get_ticks_msec() < _flash_until and _flash_text != ""
	if flash:
		txt = "▶ " + _flash_text + "       " + txt
	if txt != _status_text:
		_status_text = txt
		_status.text = txt
	_status.add_theme_color_override("font_color", G.GOLD if flash else G.PAPER)


## 视窗宽度不够用时（比如 BPM 很高），状态栏里的 span 用一位小数显示
func _str_span() -> String:
	return str(snappedf(span, 0.1))


func _sep_text() -> String:
	if _stem_ready:
		return "分轨 ✓"
	var st: Dictionary = SongSeparate.status(song_id)
	match str(st["state"]):
		"running":
			return "分轨中 %d%%" % int(st["pct"])
		"failed":
			return "分轨失败"
		"noenv":
			return "无分离环境（合成音色）"
		"idle":
			SongSeparate.start_async(song_id)
			return "分轨排队中"
	return ""


# ---------------------------------------------------------------- 预览声音

func _preview(l: int, at: float) -> void:
	if bool(_silent.get(l, false)):
		return
	var src := SongLibrary.stem_path(song_id, LANE_STEM[l]) if _stem_ready else ""
	if src != "" and _scrub != null:
		var s := _streams.get(l, null) as AudioStream
		if s != null:
			if _scrub.stream != s:
				_scrub.stream = s
			# 试听时把这条轨放主声位，同时让人声一直在
			_scrub.volume_db = 0.0
			_scrub.play(maxf(0.0, at - 0.03))
			_voice_preview(at)
			return
	Sfx.play(LANE_FALLBACK[l], -8.0, 0.0, "Melody")


## 试听时的人声：单独一个播放器，跟着播放头走（不判定）
func _voice_preview(at: float) -> void:
	if _voice_player == null:
		var vp := SongLibrary.stem_path(song_id, "vocals")
		if vp == "":
			return
		_voice_player = AudioStreamPlayer.new()
		_voice_player.bus = "Bed"
		_voice_player.stream = SongImport.load_audio(vp)
		add_child(_voice_player)
	if _voice_player.stream == null:
		return
	if _voice_player.playing and absf(_voice_player.get_playback_position() - at) < 0.25:
		return
	_voice_player.stop()
	_voice_player.play(maxf(0.0, at - 0.03))


## 该轨的音频流只解码一次；首次打点时主线程会等这几十毫秒，之后直接复用。
## （音频流对象只能在主线程创建，所以不放后台线程。）
func _lane_stream(l: int) -> AudioStream:
	if _streams.has(l):
		return _streams[l]
	var src := SongLibrary.stem_path(song_id, LANE_STEM[l]) if _stem_ready else ""
	if src == "":
		return null
	var stream := SongImport.load_audio(src)
	_streams[l] = stream
	return stream


# ---------------------------------------------------------------- 键盘

func _unhandled_key_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed:
		return
	if ev.keycode == KEY_SPACE and not ev.echo:
		toggle_play()
		accept_event()
		return
	if _board == null or not _board.has_focus():
		return
	if ev.echo and ev.keycode != KEY_LEFT and ev.keycode != KEY_RIGHT:
		return
	var k: int = ev.keycode
	var ctrl: bool = ev.ctrl_pressed or ev.meta_pressed
	if k == KEY_ESCAPE:
		_back()
	elif ctrl and k == KEY_S:
		_save()
	elif ctrl and k == KEY_A:
		selection = {}
		for e in lanes[lane]:
			selection[e] = true
		_schedule()
	elif ctrl and k == KEY_Z:
		if ev.shift_pressed:
			_redo()
		else:
			_undo()
	elif ctrl and k == KEY_Y:
		_redo()
	elif k == KEY_BACKSPACE or k == KEY_DELETE:
		_delete_selection()
	elif k == KEY_LEFT or k == KEY_RIGHT:
		if not selection.is_empty():
			var step := (0.1 if ev.shift_pressed else 0.01) * (1.0 if k == KEY_RIGHT else -1.0)
			_push_history()
			for e in selection:
				e["t"] = maxf(0.0, snappedf(float(e["t"]) + step, 0.001))
			for l in 3:
				lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
			_schedule()
	elif k == KEY_1 or k == KEY_2 or k == KEY_3:
		lane = [KEY_1, KEY_2, KEY_3].find(k)
		_flash("当前轨：%s" % LANE_SHORT[lane])
		_schedule()
	elif k == KEY_COMMA:
		speed = maxf(0.25, speed / 2.0)
	elif k == KEY_PERIOD:
		speed = minf(4.0, speed * 2.0)
	elif ACTION_KEYS.has(k):
		# 键盘：在当前乐器轨的子轨上打点；A/B/X（或 D F J）对应动作 1/2/3
		var ai := ACTION_KEYS.find(k)
		if ai < 0:
			return
		sub = ai
		_add_note(lane, current_time(), ai, not ev.alt_pressed)
	else:
		return
	accept_event()


# ---------------------------------------------------------------- 保存 / 返回

func _save() -> void:
	chart["bpm"] = float(chart.get("bpm", 120.0))
	chart["length"] = duration
	chart["lanes"] = lanes
	chart["detected"] = detected
	chart["grid"] = snap_label
	chart["stem"] = _stem_ready
	SongLibrary.save_chart(song_id, chart)
	var meta_path := "%s/meta.json" % SongLibrary.path_of(song_id)
	var meta: Dictionary = SongLibrary.read_json(meta_path, {})
	meta["bpm"] = float(chart.get("bpm", 120.0))
	meta["length"] = duration
	SongLibrary.write_json(meta_path, meta)
	_flash("已保存（鼓 %d / 吉他 %d / 钢琴 %d）" % [lanes[0].size(), lanes[1].size(), lanes[2].size()])


func _playtest() -> void:
	_save()
	var parent := get_parent()
	var sid := song_id
	_close()
	if parent != null and parent.has_method("play_imported"):
		parent.call("play_imported", sid)


func _back() -> void:
	_close()


func _close() -> void:
	SongAnalyze.clear_cache()
	if _player != null:
		_player.stop()
	if _scrub != null:
		_scrub.stop()
	if _voice_player != null:
		_voice_player.stop()
	var parent := get_parent()
	if parent != null and parent.has_method("_editor_closed"):
		parent.call("_editor_closed")
	queue_free()


# ---------------------------------------------------------------- 杂项

func _set_bpm(text: String) -> void:
	var v := float(text.strip_edges())
	if v < 40.0 or v > 300.0:
		_bpm_edit.text = _fmt_num(float(chart.get("bpm", 120.0)))
		_flash("BPM 需要在 40–300 之间")
		return
	chart["bpm"] = snappedf(v, 0.01)
	_bpm_edit.text = _fmt_num(float(chart["bpm"]))
	_wave_cache.clear()
	_schedule()


func _measure_bpm() -> void:
	if SongLibrary.has_stems(song_id):
		_apply_stem_tempo(true)
		return
	_flash("测速需要先分轨；也可以直接手动填 BPM")


func _fmt_num(v: float) -> String:
	var r := snappedf(v, 0.01)
	return str(int(r)) if is_equal_approx(r, roundf(r)) else str(r)


func _flash(msg: String) -> void:
	_flash_text = msg
	_flash_until = Time.get_ticks_msec() + 2600
	_refresh_status()


func _fmt(s: float) -> String:
	if not is_finite(s) or s < 0.0:
		return "--:--"
	return "%02d:%05.2f" % [int(s / 60.0), fmod(s, 60.0)]


func _envelope(mono: PackedFloat32Array, cols: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(maxi(1, cols))
	var n := mono.size()
	if n == 0:
		return out
	var step := float(n) / float(cols)
	for c in cols:
		var a := int(c * step)
		var b := mini(n, int((c + 1) * step))
		if b <= a:
			b = a + 1
		var lo := 0.0
		var hi := 0.0
		var stride := maxi(1, (b - a) / 16)
		var k := a
		while k < b:
			var v := mono[k]
			if v < lo:
				lo = v
			elif v > hi:
				hi = v
			k += stride
		out[c] = Vector2(lo, hi)
	return out
