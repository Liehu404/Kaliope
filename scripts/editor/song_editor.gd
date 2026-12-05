extends Control
## 标谱器：三轨时间轴 + 每轨波形 + 播放头，边听边打点，鼠标和键盘并重。
##
## 布局
##   工具栏   标题 / BPM / 网格吸附 / 清空 / 保存 / 试玩 / 返回
##   缩略图   整曲包络 + 视窗框，点击跳转
##   波形     三条分轨（或原曲）的波形，按乐器着色
##   时间轴   左：标尺（小节、拍、mm:ss.mmm）+ 轨头；右：网格 + 候选 + 音符 + 播放头
##   选中条   清空选中 / 对齐 / 转长按 / 转点击 / 重做 / 用选中设区间
##   走带条   ▶ ⏸ / 快退快进 / 速度 / 状态（时间、小节、拍、选中数、分离进度）
##
## 鼠标
##   时间轴空白单击          在该轨、该时间放一个音符（吸附网格，并吸到附近检音候选）
##   单击音符 / Shift 单击   选中 / 多选
##   拖动音符                左右改时间、上下换轨；拖长按音符尾部改长度
##   空白按下后拖动          擦听（播放头跟随）
##   右键单击 / 右键拖动      删除 / 橡皮擦
##   滚轮                    横向缩放；Shift+滚轮平移
##   按住 Alt                临时关闭吸附
##   双击音符                tap ↔ hold
##
## 键盘（时间轴有焦点时）
##   空格 播放/暂停   D F J 在播放头加音符   1 2 3 选轨   , . 速度
##   ← → 微调 10ms（Shift 100ms）   Backspace/Delete 删除
##   Ctrl+A 全选当前轨   Ctrl+Z 撤销   Ctrl+Y 重做   [ ] 设循环   Esc 返回

const SongSeparate := preload("res://scripts/song/song_separate.gd")
const SongDetect := preload("res://scripts/song/song_detect.gd")

const LANE_NAMES := ["鼓", "贝斯/吉他", "其他/钢琴"]
const LANE_KEYS := [KEY_D, KEY_F, KEY_J]
const LANE_ICONS := ["🥁", "🎸", "🎹"]
const LANE_COLORS := [Color("FF6A2B"), Color("2F6BFF"), Color("B25CFF")]
const LANE_STEM := ["drums", "bass", "other"]
const LANE_FALLBACK := ["drum_snare", "lead_72", "marimba_72"]

const HEADCUT := 176.0     # 左侧标尺宽度
const MIN_SPAN := 2.0
const MAX_SPAN := 40.0
const DRAG_PX := 4.0
const SNAP_CAND := 0.04    # 放置时吸到检音候选的半径（秒）

var song_id := ""
var chart: Dictionary = {}
var lanes: Array = [[], [], []]
var detected: Dictionary = {}
var selection: Dictionary = {}      # note Dictionary -> true（引用，排序后仍指向同一音符）
var playing := false
var speed := 1.0
var t := 0.0
var duration := 0.0
var loop := Vector2(-1.0, -1.0)
var lane := 0
var span := 4.0                     # 当前视窗宽度（秒），播放中每帧按拍子重算
var snap_label := "1/8"
var _playing_follow := true

var _player: AudioStreamPlayer
var _scrub_player: AudioStreamPlayer
var _wave: Control
var _tl: Control
var _thumb: Control
var _status: Label
var _sel_label: Label
var _grid_sel: OptionButton
var _bpm_edit: LineEdit
var _history: Array = []
var _future: Array = []
var _drag := {}                     # {kind, x0, y0, orig: [...] , moved}
var _marquee: Rect2               # 拖动框（拖音符时显示范围提示）
var _next_id := 1
var _flash_text := ""
var _flash_until := 0
var _stem_ready := false
var _mono_cache := {}
var _env_cache := {}
var _silent := {}
var _hover_lane := -1
var _hover_t := 0.0
var _poll_t := 0.0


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
	# 自动分析出来的 BPM 经常不准，没有显式 grid 时先不加混淆、不吸附
	snap_label = str(chart.get("grid", "关闭"))
	duration = float(chart.get("length", 0.0))
	if duration <= 0.0:
		_fill_duration()
	_attach_players()
	_stem_ready = SongLibrary.has_stems(song_id)
	if _stem_ready:
		_apply_stem_tempo()
	_refresh_sources()
	_build()


func _fill_duration() -> void:
	var audio := SongLibrary.audio_path(song_id)
	var s: AudioStream = SongImport.load_audio(audio) if audio != "" else null
	duration = s.get_length() if s is AudioStream else 0.0
	chart["length"] = duration


## 分轨时 Python 会把鼓轨测出的 BPM 写进 stems/info.json；
## 自动分析的 BPM 很不靠谱，这里用它覆盖一次，并且至少把格子调到四分音符能分辨的宽度。
func _apply_stem_tempo(announce: bool = false) -> void:
	var info: Variant = SongLibrary.read_json("%s/info.json" % SongLibrary.stems_dir(song_id), {})
	if info is Dictionary and float(info.get("bpm", 0.0)) > 0.0:
		var b: float = float(info["bpm"])
		if absf(b - float(chart.get("bpm", 0.0))) > 0.05 or announce:
			chart["bpm"] = b
			_flash("分轨测得 BPM %.1f" % b)
			_bpm_edit_query()
	span = maxf(MIN_SPAN, 60.0 / float(chart.get("bpm", 120.0)) * 8.0)   # 视窗默认 8 拍


func _attach_players() -> void:
	var audio := SongLibrary.audio_path(song_id)
	_player = AudioStreamPlayer.new()
	_player.bus = "Bed"
	add_child(_player)
	_scrub_player = AudioStreamPlayer.new()
	_scrub_player.bus = "Bed"
	add_child(_scrub_player)
	if audio != "":
		_player.stream = SongImport.load_audio(audio)
		if _player.stream is AudioStream and duration <= 0.0:
			duration = _player.stream.get_length()
			chart["length"] = duration


func _refresh_sources() -> void:
	_mono_cache.clear()
	_env_cache.clear()


func _lane_src(l: int) -> String:
	if _stem_ready:
		var p := SongLibrary.stem_path(song_id, LANE_STEM[l])
		if p != "":
			return p
	return SongLibrary.audio_path(song_id) if l == 0 else ""


func _lane_mono(l: int) -> PackedFloat32Array:
	if _mono_cache.has(l):
		return _mono_cache[l]
	var out := PackedFloat32Array()
	var src := _lane_src(l)
	if src.get_extension().to_lower() == "wav":
		var pcm := SongAnalyze.read_pcm_fast(src)
		if not pcm.is_empty():
			out = pcm.get("mono", pcm["left"])
	_mono_cache[l] = out
	return out


# ---------------------------------------------------------------- build

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = G.INK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 14
	col.offset_right = -14
	col.offset_top = 10
	col.offset_bottom = -10
	col.add_theme_constant_override("separation", 6)
	add_child(col)
	col.add_child(_toolbar())

	_thumb = _make_canvas(_draw_thumb)
	_thumb.custom_minimum_size = Vector2(0, 32)
	_thumb.gui_input.connect(_on_thumb_input)
	col.add_child(_thumb)

	_wave = _make_canvas(_draw_wave)
	_wave.custom_minimum_size = Vector2(0, 96)
	col.add_child(_wave)

	_tl = _make_canvas(_draw_timeline, Control.MOUSE_FILTER_STOP)
	_tl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tl.focus_mode = Control.FOCUS_ALL
	_tl.gui_input.connect(_on_tl_input)
	col.add_child(_tl)

	col.add_child(_selbar())
	col.add_child(_transport())
	_tl.grab_focus()
	_refresh()


func _make_canvas(drawer: Callable, filter: int = Control.MOUSE_FILTER_IGNORE) -> Control:
	var c := Control.new()
	c.mouse_filter = filter
	c.draw.connect(drawer)
	return c


func _toolbar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "标谱 · %s" % str(chart.get("title", song_id))
	title.add_theme_font_override("font", G.font("cn"))
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", G.PAPER)
	row.add_child(title)
	var bpm_lbl := Label.new()
	bpm_lbl.text = "BPM"
	bpm_lbl.add_theme_font_override("font", G.font("cn"))
	bpm_lbl.add_theme_color_override("font_color", G.GRAY)
	row.add_child(bpm_lbl)
	_bpm_edit = LineEdit.new()
	_bpm_edit.text = _fmt_num(float(chart.get("bpm", 120.0)))
	_bpm_edit.custom_minimum_size = Vector2(72, 0)
	_bpm_edit.tooltip_text = "自动分析的 BPM 常常不准，格子和小节线以这里为准"
	_bpm_edit.text_submitted.connect(func(t): _set_bpm(t))
	_bpm_edit.focus_exited.connect(func(): _set_bpm(_bpm_edit.text))
	row.add_child(_bpm_edit)
	row.add_child(_button("测速", _measure_bpm))
	row.add_child(_spacer())

	var gl := Label.new()
	gl.text = "吸附"
	gl.add_theme_font_override("font", G.font("cn"))
	gl.add_theme_color_override("font_color", G.GRAY)
	row.add_child(gl)
	_grid_sel = OptionButton.new()
	_grid_sel.focus_mode = Control.FOCUS_NONE
	for name in ["关闭", "1/4", "1/8", "1/16", "三连"]:
		_grid_sel.add_item(name)
		_grid_sel.set_item_metadata(_grid_sel.item_count - 1, name)
	_grid_sel.select(["关闭", "1/4", "1/8", "1/16", "三连"].find(snap_label))
	_grid_sel.item_selected.connect(func(i):
		snap_label = str(_grid_sel.get_item_metadata(i))
		_flash("吸附：%s" % snap_label))
	row.add_child(_grid_sel)

	for spec in [["清空当前轨", _clear_lane], ["保存 Ctrl+S", _save], ["试玩", _playtest], ["返回 Esc", _back]]:
		row.add_child(_button(spec[0], spec[1]))
	return row


func _selbar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var l := Label.new()
	l.text = "选中"
	l.add_theme_color_override("font_color", G.GRAY)
	l.add_theme_font_override("font", G.font("cn"))
	row.add_child(l)
	_sel_label = Label.new()
	_sel_label.text = "无"
	_sel_label.add_theme_color_override("font_color", G.GOLD)
	_sel_label.add_theme_font_override("font", G.font("cn"))
	row.add_child(_sel_label)
	for spec in [["清空选中", _delete_selection], ["对齐节拍", _snap], ["转长按", _to_hold],
			["转点击", _to_tap], ["重做 Ctrl+Y", _redo], ["用选中设区间", _set_loop_from_selection]]:
		row.add_child(_button(spec[0], spec[1]))
	return row


func _transport() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_button("▶ 空格", toggle_play))
	row.add_child(_button("◀◀", func(): seek(current_time() - 5.0)))
	row.add_child(_button("▶▶", func(): seek(current_time() + 5.0)))
	for spec in [["0.5x", 0.5], ["1x", 1.0], ["2x", 2.0]]:
		row.add_child(_button(spec[0], func(): speed = spec[1]; _refresh()))
	row.add_child(_spacer())
	_status = Label.new()
	_status.add_theme_font_override("font", G.font("cn"))
	_status.add_theme_color_override("font_color", G.PAPER)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_status)
	return row


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	b.add_theme_font_override("font", G.font("cn"))
	b.add_theme_font_size_override("font_size", 15)
	var s := StyleBoxFlat.new()
	s.bg_color = G.PAPER
	s.border_color = G.INK
	s.set_border_width_all(2)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	b.add_theme_stylebox_override("normal", s)
	b.add_theme_color_override("font_color", G.INK)
	return b


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


# ---------------------------------------------------------------- geometry



var _manual_center := 0.0


func _view_t0() -> float:
	var c := current_time() if playing else _manual_center
	return maxf(0.0, c - span / 2.0)


func _x_of(time: float, w: float) -> float:
	return HEADCUT + (time - _view_t0()) / span * maxf(1.0, w - HEADCUT)


func _time_at(x: float, w: float) -> float:
	return _view_t0() + (x - HEADCUT) / maxf(1.0, w - HEADCUT) * span


func _lane_index(y: float, sz: Vector2) -> int:
	if y < 0.0 or y >= sz.y:
		return -1
	return clampi(int(floor(y / (sz.y / 3.0))), 0, 2)


func _lane_mid(l: int, sz: Vector2) -> float:
	return (l + 0.5) * sz.y / 3.0


# ---------------------------------------------------------------- drawing

func _draw_thumb() -> void:
	var sz := _thumb.size
	var c := _thumb
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.06, 0.06, 0.10))
	if duration <= 0.0 or sz.x < 2.0:
		return
	var mono := _lane_mono(0)
	for l in [1, 2]:
		if mono.is_empty():
			mono = _lane_mono(l)
	var mid := sz.y * 0.5
	var cols := int(sz.x)
	if not mono.is_empty():
		var env := SongAnalyze.envelope(mono, cols)
		var amp := sz.y * 0.42
		for i in cols:
			var e := env[i]
			c.draw_line(Vector2(i + 0.5, mid - e.y * amp), Vector2(i + 0.5, mid - e.x * amp), Color(1, 1, 1, 0.35))
	else:
		for i in 40:
			var x := sz.x * i / 39.0
			c.draw_line(Vector2(x, 0), Vector2(x, sz.y), Color(1, 1, 1, 0.06))
	var x0 := sz.x * clampf(_view_t0() / duration, 0.0, 1.0)
	var x1 := sz.x * clampf((_view_t0() + span) / duration, 0.0, 1.0)
	c.draw_rect(Rect2(x0, 0, maxf(3.0, x1 - x0), sz.y), Color(0.29, 0.82, 1.0, 0.20))
	c.draw_rect(Rect2(x0, 0, maxf(3.0, x1 - x0), sz.y), Color(0.29, 0.82, 1.0, 0.8), false, 1.5)
	var ph := sz.x * clampf(current_time() / duration, 0.0, 1.0)
	c.draw_line(Vector2(ph, 0), Vector2(ph, sz.y), G.GOLD, 2.0)


func _draw_wave() -> void:
	var sz := _wave.size
	var c := _wave
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.035, 0.04, 0.06))
	if duration <= 0.0 or sz.x <= HEADCUT + 4.0:
		return
	var t0 := _view_t0()
	var lane_h := sz.y / 3.0
	var w := sz.x - HEADCUT
	for l in 3:
		var y0 := l * lane_h
		var mid := y0 + lane_h * 0.5
		if l > 0:
			c.draw_line(Vector2(0, y0), Vector2(sz.x, y0), Color(1, 1, 1, 0.08))
		c.draw_string(G.font("cn"), Vector2(10, mid + 6), "%s %s" % [LANE_ICONS[l], LANE_NAMES[l]],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, LANE_COLORS[l])
		var mono := _lane_mono(l)
		if mono.is_empty():
			continue
		var rate: int = SongAnalyze.read_pcm_fast(_lane_src(l)).get("rate", 44100)
		if rate <= 0:
			rate = 44100
		var a := int(t0 * rate)
		var b := int(minf((t0 + span) * rate, mono.size()))
		if b <= a:
			continue
		var step := maxi(1, int((b - a) / maxf(1.0, w)))
		var amp := lane_h * 0.42
		var col: Color = LANE_COLORS[l]
		col.a = 0.5
		var prev_x := HEADCUT
		var prev_top := mid
		var i := a
		var j := 0
		while i < b:
			var lo := 0.0
			var hi := 0.0
			var end := mini(i + step, b)
			for k in range(i, end):
				var v := mono[k]
				if v < lo: lo = v
				elif v > hi: hi = v
			var x := HEADCUT + (j + 0.5) / float(w) * w
			var y_top := mid - hi * amp
			var y_bot := mid - lo * amp
			c.draw_line(Vector2(x, y_top), Vector2(x, y_bot), col)
			if j > 0:
				c.draw_line(Vector2(prev_x, prev_top), Vector2(x, y_top), col)
			prev_x = x
			prev_top = y_top
			i = end
			j += 1
	var ph := _x_of(current_time(), sz.x)
	c.draw_line(Vector2(ph, 0), Vector2(ph, sz.y), Color(0.29, 0.82, 1.0), 2.0)


func _draw_timeline() -> void:
	var sz := _tl.size
	var c := _tl
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.05, 0.05, 0.09))
	if duration <= 0.0 or sz.x <= HEADCUT + 4.0:
		return
	var lane_h := sz.y / 3.0
	var bpm := float(chart.get("bpm", 120.0))
	var beat := 60.0 / bpm
	var bar := beat * 4.0
	var grid := _grid_seconds()
	var t0 := _view_t0()
	var w := sz.x - HEADCUT
	var font := G.font("cn")

	# 轨道底色
	for l in 3:
		var col := Color(1, 1, 1, 0.035 if l % 2 == 0 else 0.015)
		if l == lane:
			col = Color(1, 1, 1, 0.065)
		if _silent.get(l, false):
			col = Color(1, 0.3, 0.3, 0.04)
		c.draw_rect(Rect2(HEADCUT, l * lane_h, w, lane_h), col)

	# 网格：小节线、拍线、细分
	var step := grid
	if step < beat * 0.5 - 1e-4 and span / step > 600.0:
		step = beat * 0.5
	var bb := floorf(t0 / step) * step
	var guard := 0
	while bb <= t0 + span + step and guard < 5000:
		var x := _x_of(bb, sz.x)
		if x >= HEADCUT - 1:
			var ratio_bar := fposmod(bb, bar)
			var ratio_beat := fposmod(bb, beat)
			var is_bar := ratio_bar < 1e-4 or bar - ratio_bar < 1e-4
			var is_beat := ratio_beat < 1e-4 or beat - ratio_beat < 1e-4
			var col := Color(1, 1, 1, 0.05)
			var wid := 1.0
			if is_bar:
				col = Color(1, 1, 1, 0.22)
				wid = 2.0
			elif is_beat:
				col = Color(1, 1, 1, 0.12)
			c.draw_line(Vector2(x, 0), Vector2(x, sz.y), col, wid)
		bb += step
		guard += 1

	# 循环区间
	if loop.x >= 0.0:
		var lx0 := _x_of(loop.x, sz.x)
		var lx1 := _x_of(loop.y, sz.x)
		c.draw_rect(Rect2(lx0, 0, lx1 - lx0, sz.y), Color(0.29, 0.82, 1.0, 0.07))
		c.draw_line(Vector2(lx0, 0), Vector2(lx0, sz.y), Color(0.29, 0.82, 1.0, 0.7), 1.0)
		c.draw_line(Vector2(lx1, 0), Vector2(lx1, sz.y), Color(0.29, 0.82, 1.0, 0.7), 1.0)

	# 候选音符（淡）
	for l in 3:
		var ymid := _lane_mid(l, sz)
		for d in (detected.get(LANE_STEM[l], []) as Array):
			var dt := float(d.get("t", 0.0))
			if dt < t0 - 0.05 or dt > t0 + span + 0.05:
				continue
			var col: Color = LANE_COLORS[l]
			col.a = 0.18 + 0.35 * float(d.get("strength", 0.5))
			c.draw_rect(Rect2(_x_of(dt, sz.x) - 2, ymid - 12, 4, 24), col)

	# 已标音符
	for l in 3:
		var ymid := _lane_mid(l, sz)
		for e in lanes[l]:
			var nt := float(e["t"])
			var is_hold: bool = str(e.get("type", "tap")) == "hold"
			var x := _x_of(nt, sz.x)
			var x2 := _x_of(nt + float(e.get("dur", 0.25)), sz.x) if is_hold else x + 7.0
			if x2 < HEADCUT - 20 or x > sz.x + 20:
				continue
			var ww := maxf(6.0, x2 - x)
			var sel := selection.has(e)
			var col: Color = Color.WHITE if sel else LANE_COLORS[l]
			var h := 9.0 if is_hold else 14.0
			c.draw_rect(Rect2(x, ymid - h / 2, ww, h), col)
			if is_hold:
				c.draw_rect(Rect2(x2 - 3, ymid - 7, 3, 14), Color.WHITE)
			if sel:
				c.draw_rect(Rect2(x - 2, ymid - h / 2 - 2, ww + 4, h + 4), Color.WHITE, false, 2.0)
		_warn_marker(c, l, sz)

	# 标尺（左侧）
	c.draw_rect(Rect2(0, 0, HEADCUT, sz.y), Color(0.08, 0.07, 0.13))
	var rb := floorf(t0 / bar) * bar
	var rn := 0
	while rb <= t0 + span + bar and rn < 2000:
		var rx := _x_of(rb, sz.x)
		if rx >= HEADCUT - 2 and rb >= 0.0:
			var bar_no := int(round(rb / bar)) + 1
			c.draw_line(Vector2(HEADCUT - 6, 0), Vector2(HEADCUT - 6, sz.y), Color(1, 1, 1, 0.15), 1.0)
			c.draw_string(font, Vector2(8, 19), "第 %d 小节" % bar_no, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, G.PAPER)
			c.draw_string(font, Vector2(8, 33), _fmt(rb), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.45))
			for q in range(1, 4):
				var bxp := _x_of(rb + q * beat, sz.x)
				if bxp >= HEADCUT - 2:
					c.draw_line(Vector2(bxp, 0), Vector2(bxp, sz.y), Color(1, 1, 1, 0.05), 1.0)
		rb += bar
		rn += 1

	# 轨头
	for l in 3:
		var yc := l * lane_h
		var ymid := _lane_mid(l, sz)
		c.draw_rect(Rect2(0, yc + 3, 6, lane_h - 6), LANE_COLORS[l])
		c.draw_string(font, Vector2(14, ymid - 12), "%s %s" % [LANE_ICONS[l], LANE_NAMES[l]],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, LANE_COLORS[l])
		var cand := (detected.get(LANE_STEM[l], []) as Array).size()
		c.draw_string(font, Vector2(14, ymid + 4), "键 %s · 候选 %d" % [OS.get_keycode_string(LANE_KEYS[l]), cand],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.45))
		var my := ymid + 12
		c.draw_rect(Rect2(14, my, 24, 15), Color(1, 1, 1, 0.6 if _silent.get(l, false) else 0.18))
		c.draw_string(font, Vector2(21, my + 12), "M", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, G.INK)
		c.draw_rect(Rect2(44, my, 24, 15), Color(0.29, 0.82, 1.0, 0.6 if l == lane else 0.18))
		c.draw_string(font, Vector2(51, my + 12), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, G.INK)

	# 悬停标（时间单位清楚）
	if _hover_lane >= 0 and _drag.is_empty():
		var hx := _x_of(_hover_t, sz.x)
		if hx >= HEADCUT:
			c.draw_line(Vector2(hx, 0), Vector2(hx, sz.y), Color(1, 1, 1, 0.25), 1.0)
			var txt := "%s  %d-%d拍" % [_fmt(_hover_t), int(_hover_t / beat / 4.0) + 1, int(fmod(_hover_t / beat, 4.0)) + 1]
			var box_x := minf(hx + 4, sz.x - 150)
			c.draw_rect(Rect2(box_x, 2, 146, 18), Color(0, 0, 0, 0.6))
			c.draw_string(font, Vector2(box_x + 6, 16), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, G.PAPER)

	# 播放头
	var ph := _x_of(current_time(), sz.x)
	c.draw_line(Vector2(ph, 0), Vector2(ph, sz.y), Color(0.29, 0.82, 1.0), 2.0)


func _warn_marker(c: Control, l: int, sz: Vector2) -> void:
	var arr: Array = lanes[l]
	var n := 0
	for i in range(1, arr.size()):
		if absf(float(arr[i]["t"]) - float(arr[i - 1]["t"])) < 0.03:
			n += 1
	if n > 0:
		c.draw_string(G.font("cn"), Vector2(sz.x - 26, _lane_mid(l, sz) + 5), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 0.8, 0.2))


# ---------------------------------------------------------------- transport

func toggle_play() -> void:
	if playing:
		pause()
	else:
		play()


func play() -> void:
	if _player == null or _player.stream == null:
		_flash("没有音频，无法播放")
		return
	_manual_center = t
	_player.play(t)
	playing = true
	_refresh()


func pause() -> void:
	if playing:
		t = current_time()
		_manual_center = t
	if _player != null:
		_player.stop()
	playing = false
	_refresh()


func current_time() -> float:
	if playing and _player != null:
		return maxf(0.0, _player.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency())
	return t


func seek(sec: float) -> void:
	var was := playing
	if _player != null:
		_player.stop()
	t = clampf(sec, 0.0, maxf(0.0, duration - 0.02))
	_manual_center = t
	if was and _player != null:
		_player.play(t)
	_refresh()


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
			_manual_center = duration
		else:
			t = now
	_poll_t += dt
	if _poll_t > 0.8:
		_poll_t = 0.0
		_check_stems()
	_refresh()


func _check_stems() -> void:
	if _stem_ready or song_id == "":
		return
	SongSeparate.poll(song_id)
	var st: Dictionary = SongSeparate.status(song_id)
	if st["state"] == "done":
		_stem_ready = true
		_apply_stem_tempo()
		_refresh_sources()
		if (detected.get("drums", []) as Array).is_empty():
			detected = SongDetect.detect_stems(song_id)
			chart["detected"] = detected
		_flash("分轨就绪：按轨试听 + 自动候选已生成")
	elif st["state"] == "idle":
		SongSeparate.start_async(song_id)


# ---------------------------------------------------------------- editing

## 去掉多余的小数位：75.0 -> "75"，74.95 -> "74.95"
func _fmt_num(v: float) -> String:
	var r := snappedf(v, 0.01)
	return str(int(r)) if is_equal_approx(r, roundf(r)) else str(r)


func _bpm_edit_query() -> void:
	if _bpm_edit != null:
		_bpm_edit.text = _fmt_num(float(chart.get("bpm", 120.0)))


func _set_bpm(text: String) -> void:
	var v := float(text.strip_edges())
	if v < 40.0 or v > 300.0:
		_bpm_edit.text = _fmt_num(float(chart.get("bpm", 120.0)))
		_flash("BPM 需要在 40–300 之间")
		return
	chart["bpm"] = snappedf(v, 0.01)
	_bpm_edit.text = _fmt_num(float(chart["bpm"]))
	_refresh()


## 测速：分轨时 Python 已给出 BPM（写在 stems/info.json，导入后就自动用上了）；
## 没有分轨就直接提示去跑分离，避免在 GDScript 里逐帧解码压缩音频。
func _measure_bpm() -> void:
	if SongLibrary.has_stems(song_id):
		_apply_stem_tempo(true)
		return
	_flash("测速需要先分轨；也可以直接手动填 BPM")


func _grid_seconds() -> float:
	var beat := 60.0 / float(chart.get("bpm", 120.0))
	match snap_label:
		"1/4": return beat
		"1/8": return beat / 2.0
		"1/16": return beat / 4.0
		"三连": return beat / 3.0
	return beat / 2.0


func _snap_time(at: float, use_snap: bool = true) -> float:
	if not use_snap or snap_label == "关闭":
		return snappedf(at, 0.001)
	var g := _grid_seconds()
	var s := snappedf(at / g, 1.0) * g
	# 吸附到网格后，再往最近的检音候选靠一靠（不超过 SNAP_CAND）
	var best := s
	var best_d := SNAP_CAND
	for l in 3:
		for d in (detected.get(LANE_STEM[l], []) as Array):
			var dt := float(d.get("t", 0.0))
			var dist := absf(dt - s)
			if dist < best_d:
				best_d = dist
				best = dt
	return snappedf(clampf(best, 0.0, duration), 0.001)


func _push_history() -> void:
	_history.append(_snapshot())
	if _history.size() > 200:
		_history.pop_front()
	_future.clear()


func _snapshot() -> Dictionary:
	return {
		"lanes": lanes.duplicate(true),
		"detected": detected.duplicate(true),
		"ids": selection.keys().map(func(e): return int(e.get("id", -1))),
	}


func _restore(snap: Dictionary) -> void:
	# 快照没有对象引用，只能按 id 重建；重建后 selection 指向新的对象
	lanes = (snap["lanes"] as Array).duplicate(true)
	detected = (snap["detected"] as Dictionary).duplicate(true)
	selection = {}
	var ids: Array = snap.get("ids", [])
	_next_id = 1
	for l in 3:
		for n in lanes[l]:
			_next_id = maxi(_next_id, int(n.get("id", 0)) + 1)
			if ids.has(int(n.get("id", -1))):
				selection[n] = true


func undo() -> void:
	if _history.is_empty():
		return
	_future.append(_snapshot())
	_restore(_history.pop_back())
	_refresh()


func _redo() -> void:
	if _future.is_empty():
		return
	_history.append(_snapshot())
	_restore(_future.pop_back())
	_refresh()


func add_note(l: int, at: float, use_snap: bool = true) -> Dictionary:
	_push_history()
	var n := {"t": _snap_time(at, use_snap), "dur": 0.25, "type": "tap", "id": _next_id}
	_next_id += 1
	lanes[l].append(n)
	lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	selection = {n: true}
	_preview(l, float(n["t"]))
	_refresh()
	return n


func _delete_selection() -> void:
	if selection.is_empty():
		return
	_push_history()
	var doomed := selection.keys()
	for l in 3:
		lanes[l] = lanes[l].filter(func(n): return not doomed.has(n))
	selection = {}
	_refresh()


func _delete_note(n: Dictionary) -> bool:
	for l in 3:
		var idx: int = lanes[l].find(n)
		if idx >= 0:
			lanes[l].remove_at(idx)
			selection.erase(n)
			return true
	return false


func _clear_lane() -> void:
	_push_history()
	lanes[lane] = []
	selection = {}
	_flash("已清空「%s」" % LANE_NAMES[lane])
	_refresh()


func _snap() -> void:
	if selection.is_empty():
		return
	_push_history()
	for e in selection:
		e["t"] = _snap_time(float(e["t"]), true)
	for l in 3:
		lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	_flash("已对齐到 %s 网格" % snap_label)
	_refresh()


func _to_hold() -> void:
	if selection.is_empty():
		return
	_push_history()
	for e in selection:
		e["type"] = "hold"
		e["dur"] = maxf(float(e.get("dur", 0.25)), _grid_seconds() * 2.0)
	_refresh()


func _to_tap() -> void:
	if selection.is_empty():
		return
	_push_history()
	for e in selection:
		e["type"] = "tap"
		e["dur"] = 0.25
	_refresh()


func _nudge(dt: float) -> void:
	if selection.is_empty():
		return
	_push_history()
	for e in selection:
		e["t"] = maxf(0.0, snappedf(float(e["t"]) + dt, 0.001))
	for l in 3:
		lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
	_refresh()


func _set_loop_from_selection() -> void:
	if selection.is_empty():
		_flash("先选中至少一个音符")
		return
	var lo := INF
	var hi := -INF
	for e in selection:
		lo = minf(lo, float(e["t"]))
		hi = maxf(hi, float(e["t"]) + float(e.get("dur", 0.0)))
	loop = Vector2(maxf(0.0, lo - 0.2), minf(duration, hi + 0.2))
	_flash("循环区间 %s – %s" % [_fmt(loop.x), _fmt(loop.y)])


## 放置/拖动音符时试听：有分轨就播这一轨的原声片段，否则播合成音色
func _preview(l: int, at: float) -> void:
	if _silent.get(l, false):
		return
	var src := SongLibrary.stem_path(song_id, LANE_STEM[l]) if _stem_ready else ""
	if src != "":
		var s := SongImport.load_audio(src)
		if s is AudioStream:
			_scrub_player.stream = s
			_scrub_player.volume_db = -6.0
			_scrub_player.play(maxf(0.0, at - 0.03))
			_scrub_player.stop()
		return
	var name: String = LANE_FALLBACK[l]
	if l == 0:
		name = ["drum_kick", "drum_snare", "drum_hat"][(selection.size() + lanes[0].size()) % 3]
	Sfx.play(name, -8.0, 0.0, "Melody")


# ---------------------------------------------------------------- mouse

func _on_tl_input(ev: InputEvent) -> void:
	var sz := _tl.size
	if sz.x <= HEADCUT + 4.0 or sz.y < 3.0:
		return
	if ev is InputEventMouseMotion:
		if _drag.is_empty():
			_hover_lane = _lane_index(ev.position.y, sz)
			_hover_t = _time_at(ev.position.x, sz.x) if ev.position.x >= HEADCUT else 0.0
		else:
			_on_drag_motion(ev.position, sz)
		return
	if not (ev is InputEventMouseButton):
		return
	if not ev.pressed:
		if ev.button_index == MOUSE_BUTTON_LEFT:
			_on_left_release(ev, sz)
		return
	match ev.button_index:
		MOUSE_BUTTON_LEFT:
			_tl.grab_focus()
			_on_left_press(ev, sz)
		MOUSE_BUTTON_RIGHT:
			_on_right_press(ev, sz)
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(ev, sz)


func _on_left_press(ev: InputEventMouseButton, sz: Vector2) -> void:
	var p := ev.position
	var l := _lane_index(p.y, sz)
	if p.x < HEADCUT:
		if l >= 0:
			var ymid := _lane_mid(l, sz)
			if p.y >= ymid + 12 and p.y <= ymid + 27:
				if p.x < 40:
					_silent[l] = not _silent.get(l, false)
					_flash("%s %s" % [LANE_NAMES[l], "静音" if _silent[l] else "取消静音"])
				else:
					lane = l
					_flash("当前轨：%s" % LANE_NAMES[l])
			else:
				lane = l
		return
	if l < 0:
		return
	var tt := _time_at(p.x, sz.x)
	var hit := _note_at_px(l, p.x, sz)
	if ev.double_click:
		_push_history()
		if hit.is_empty():
			add_note(l, tt, not ev.alt_pressed)
		else:
			var is_hold: bool = str(hit.get("type", "tap")) == "hold"
			hit["type"] = "tap" if is_hold else "hold"
			hit["dur"] = 0.25 if is_hold else maxf(_grid_seconds() * 2.0, float(hit.get("dur", 0.25)))
		_refresh()
		return
	if not hit.is_empty():
		if ev.shift_pressed or ev.ctrl_pressed:
			if selection.has(hit):
				selection.erase(hit)
			else:
				selection[hit] = true
		elif not selection.has(hit):
			selection = {hit: true}
		var resize := false
		if str(hit.get("type", "tap")) == "hold":
			var tail := _x_of(float(hit["t"]) + float(hit.get("dur", 0.25)), sz.x)
			resize = absf(p.x - tail) <= 8.0
		# 拖动前先记一次历史：拖的过程中可能跨轨，避免每跨一次就记一步
		_push_history()
		_drag = {"kind": "resize" if resize else "move", "x0": p.x, "y0": p.y,
			"orig": _drag_orig(selection), "moved": false}
		_refresh()
		return
	# 空白：按后不移动 = 放置，移动 = 擦听
	_drag = {"kind": "pending", "x0": p.x, "y0": p.y, "orig": [], "moved": false}


func _drag_orig(sel: Dictionary) -> Array:
	var out := []
	for e in sel:
		for l in 3:
			if lanes[l].has(e):
				out.append({"note": e, "lane": l, "t": float(e["t"]), "dur": float(e.get("dur", 0.25))})
				break
	return out


func _on_drag_motion(p: Vector2, sz: Vector2) -> void:
	var d := _drag
	var dx := p.x - float(d["x0"])
	var dy := p.y - float(d["y0"])
	if not d.get("moved", false) and (absf(dx) > DRAG_PX or absf(dy) > DRAG_PX):
		d["moved"] = true
	match str(d.get("kind", "")):
		"pending":
			if d.get("moved", false):
				_manual_center = _time_at(p.x, sz.x)
				playing = false
				if _player != null:
					_player.stop()
				t = _manual_center
				_scrub(p.x, sz)          # 擦听：播放头跟着走
		"move":
			var dt := dx / maxf(1.0, sz.x - HEADCUT) * span
			var dl := _lane_index(p.y, sz) - _lane_index(float(d["y0"]), sz)
			var snap := not Input.is_key_pressed(KEY_ALT)
			for o in d["orig"]:
				var e: Dictionary = o["note"]
				var target := clampi(int(o["lane"]) + dl, 0, 2)
				if target != int(o["lane"]):
					lanes[int(o["lane"])].erase(e)
					lanes[target].append(e)
					o["lane"] = target
				e["t"] = _snap_time(clampf(float(o["t"]) + dt, 0.0, duration), snap)
			for l in 3:
				lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
			_refresh()
		"resize":
			var dt := dx / maxf(1.0, sz.x - HEADCUT) * span
			var snap := not Input.is_key_pressed(KEY_ALT)
			for o in d["orig"]:
				var e: Dictionary = o["note"]
				var edge := _snap_time(float(o["t"]) + float(o["dur"]) + dt, snap)
				e["dur"] = maxf(_grid_seconds() * 0.5, edge - float(e["t"]))
			_refresh()
		"erase":
			var l := _lane_index(p.y, sz)
			if l >= 0 and p.x >= HEADCUT:
				var hit := _note_at_time(l, _time_at(p.x, sz.x))
				if not hit.is_empty():
					_delete_note(hit)
					_refresh()


func _scrub(x: float, sz: Vector2) -> void:
	if _scrub_player == null or _scrub_player.stream == null:
		return
	var at := _time_at(x, sz.x)
	if not _scrub_player.playing or absf(_scrub_player.get_playback_position() - at) > 0.12:
		_scrub_player.play(maxf(0.0, at - 0.02))


func _on_left_release(ev: InputEventMouseButton, sz: Vector2) -> void:
	var d := _drag
	_drag = {}
	if d.is_empty():
		return
	var p := ev.position
	var moved: bool = d.get("moved", false)
	match str(d.get("kind", "")):
		"pending":
			if _scrub_player != null:
				_scrub_player.stop()
			if moved:
				seek(_time_at(p.x, sz.x))
			else:
				var l := _lane_index(p.y, sz)
				if l >= 0:
					add_note(l, _time_at(p.x, sz.x), not ev.alt_pressed)
		"move", "resize":
			if moved:
				for l in 3:
					lanes[l].sort_custom(func(a, b): return a["t"] < b["t"])
				_refresh()
	_refresh()


func _on_right_press(ev: InputEventMouseButton, sz: Vector2) -> void:
	var l := _lane_index(ev.position.y, sz)
	if l < 0 or ev.position.x < HEADCUT:
		return
	_push_history()
	var hit := _note_at_time(l, _time_at(ev.position.x, sz.x))
	if not hit.is_empty():
		_delete_note(hit)
	_drag = {"kind": "erase", "x0": ev.position.x, "y0": ev.position.y, "orig": [], "moved": false}
	_refresh()


func _zoom(ev: InputEventMouseButton, sz: Vector2) -> void:
	var dir := 1.0 if ev.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
	if ev.shift_pressed or playing:
		# 平移：不改变视窗大小
		if not playing:
			_manual_center = clampf(_manual_center + dir * span * 0.12, 0.0, duration)
		elif _player != null:
			t += dir * span * 0.12
			_manual_center = t
			_player.seek(t)
	else:
		var anchor := _time_at(clampf(ev.position.x, HEADCUT, sz.x), sz.x)
		var rel := clampf((ev.position.x - HEADCUT) / maxf(1.0, sz.x - HEADCUT), 0.0, 1.0)
		var new_span := clampf(span * (1.0 / 1.2 if dir > 0.0 else 1.2), MIN_SPAN, MAX_SPAN)
		# 保持鼠标指的那一秒不动：新视窗起点 = anchor - rel * span
		_manual_center = anchor - (rel - 0.5) * new_span
		span = new_span
	_refresh()


func _on_thumb_input(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton) or not ev.pressed or duration <= 0.0:
		return
	var x := clampf(ev.position.x / maxf(1.0, _thumb.size.x), 0.0, 1.0) * duration
	if playing:
		seek(x)
	else:
		_manual_center = x
		t = x
	_refresh()


func _note_at_px(l: int, x_px: float, sz: Vector2) -> Dictionary:
	var best := {}
	var best_d := 10.0
	for e in lanes[l]:
		var x := _x_of(float(e["t"]), sz.x)
		var x2 := x + (maxf(6.0, _x_of(float(e["t"]) + float(e.get("dur", 0.25)), sz.x) - x) if str(e.get("type", "tap")) == "hold" else 8.0)
		var d := 0.0 if (x_px >= x - 4.0 and x_px <= x2 + 4.0) else minf(absf(x_px - x), absf(x_px - x2))
		if d < best_d:
			best_d = d
			best = e
	return best


func _note_at_time(l: int, at: float) -> Dictionary:
	var tol := 8.0 / maxf(1.0, _tl.size.x - HEADCUT) * span
	for e in lanes[l]:
		if absf(float(e["t"]) - at) <= tol:
			return e
	return {}


# ---------------------------------------------------------------- keyboard

func _unhandled_key_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed:
		return
	# 空格永远是播放/暂停，先于焦点检查，否则按钮/下拉框获得焦点后会吞掉它
	if ev.keycode == KEY_SPACE and not ev.echo:
		toggle_play()
		accept_event()
		return
	if _tl == null or not _tl.has_focus():
		return
	if ev.echo and ev.keycode != KEY_LEFT and ev.keycode != KEY_RIGHT:
		return
	var k: int = ev.keycode
	var ctrl: bool = ev.ctrl_pressed or ev.meta_pressed
	if k == KEY_ESCAPE:
		_back()
	elif k == KEY_SPACE:
		toggle_play()
	elif ctrl and k == KEY_S:
		_save()
	elif ctrl and k == KEY_A:
		selection = {}
		for e in lanes[lane]:
			selection[e] = true
		_refresh()
	elif ctrl and k == KEY_Z:
		if ev.shift_pressed:
			_redo()
		else:
			undo()
	elif ctrl and k == KEY_Y:
		_redo()
	elif k == KEY_BACKSPACE or k == KEY_DELETE:
		_delete_selection()
	elif k == KEY_LEFT:
		_nudge(-(0.1 if ev.shift_pressed else 0.01))
	elif k == KEY_RIGHT:
		_nudge(0.1 if ev.shift_pressed else 0.01)
	elif k == KEY_1 or k == KEY_2 or k == KEY_3:
		lane = [KEY_1, KEY_2, KEY_3].find(k)
		_flash("当前轨：%s" % LANE_NAMES[lane])
	elif k == KEY_COMMA:
		speed = maxf(0.25, speed / 2.0)
	elif k == KEY_PERIOD:
		speed = minf(4.0, speed * 2.0)
	elif k == KEY_BRACKETLEFT:
		loop.x = current_time()
	elif k == KEY_BRACKETRIGHT:
		loop.y = current_time()
	elif LANE_KEYS.has(k):
		add_note(LANE_KEYS.find(k), current_time(), not ev.alt_pressed)
	else:
		return
	accept_event()


# ---------------------------------------------------------------- save / close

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
	_flash("已保存")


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
	# 原曲本身就长，解出来的 PCM 可能几十 MB；按 wav 缓存会一直占着，关掉编辑器就释放
	SongAnalyze.clear_cache()
	if _player != null:
		_player.stop()
	if _scrub_player != null:
		_scrub_player.stop()
	var parent := get_parent()
	if parent != null and parent.has_method("_editor_closed"):
		parent.call("_editor_closed")
	queue_free()


# ---------------------------------------------------------------- status

func _refresh() -> void:
	if _status == null:
		return
	var now := current_time()
	var beat := 60.0 / float(chart.get("bpm", 120.0))
	var bar_no := int(now / beat / 4.0) + 1
	var beat_no := fmod(now / beat, 4.0) + 1.0
	var txt := "%s / %s   第 %d 小节 %.1f 拍   %s   选中 %d   %s" % [
		_fmt(now), _fmt(duration), bar_no, beat_no, _speed_str(), selection.size(), snap_label]
	var warns := _warn_count()
	if warns > 0:
		txt += "   ⚠ %d" % warns
	var sep := _sep_text()
	if sep != "":
		txt += "   · " + sep
	if _flash_text != "" and Time.get_ticks_msec() < _flash_until:
		txt = _flash_text + "   |   " + txt
	_status.text = txt
	_sel_label.text = "无" if selection.is_empty() else ("%d 个" % selection.size())
	_wave.queue_redraw()
	_tl.queue_redraw()
	_thumb.queue_redraw()


func _speed_str() -> String:
	return str(speed) + "x"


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


func _warn_count() -> int:
	var n := 0
	for l in 3:
		var arr: Array = lanes[l]
		for i in range(1, arr.size()):
			if absf(float(arr[i]["t"]) - float(arr[i - 1]["t"])) < 0.03:
				n += 1
	return n


func _flash(msg: String) -> void:
	_flash_text = msg
	_flash_until = Time.get_ticks_msec() + 2500


func _fmt(s: float) -> String:
	if not is_finite(s) or s < 0.0:
		return "--:--"
	return "%02d:%05.2f" % [int(s / 60.0), fmod(s, 60.0)]
