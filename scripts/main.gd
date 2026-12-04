extends Node3D
## 主场景：搭起 3D 舞台、相机、后处理，并驱动屏幕流程。

const PerformanceScene := preload("res://scripts/game/performance.gd")
const ChartPerformance := preload("res://scripts/game/chart_performance.gd")
const SongEditor := preload("res://scripts/editor/song_editor.gd")

var performance: Node3D
var imported_id := ""   # 非空时用 chart_performance 玩导入歌曲
var overlay: CanvasLayer
var menu := Control.new()
var start_button := Button.new()
var stage: Stage
var rig: CamRig
var post: Post
var env: WorldEnvironment


func _ready() -> void:
	get_window().title = "Kaliope"
	_go_fullscreen()
	_make_env()
	stage = Stage.new()
	add_child(stage)
	rig = CamRig.new()
	add_child(rig)
	post = Post.new()
	add_child(post)
	_make_menu()
	_title()
	_setup_title_buttons()
	if GameSession.start_imported != "":
		var want := GameSession.start_imported
		GameSession.start_imported = ""
		_play_imported(want)


## 默认铺满显示器（无边框窗口，不独占显示），F11 在两种模式间切换。
func _go_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var w := get_window()
	w.mode = Window.MODE_FULLSCREEN
	w.borderless = true
	# 按当前显示器的实际分辨率渲染，回退到 1920×1080。
	var size := w.size
	w.content_scale_size = size if size.x >= 640 else Vector2i(1920, 1080)


func _toggle_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var w := get_window()
	if w.mode == Window.MODE_FULLSCREEN:
		var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
		var size := (screen.size * 3 / 5).snapped(Vector2i(2, 2))
		w.mode = Window.MODE_WINDOWED
		w.size = size
		w.position = screen.position + (screen.size - size) / 2
		w.content_scale_size = Vector2i(1920, 1080)
	else:
		w.mode = Window.MODE_FULLSCREEN
		w.content_scale_size = w.size


func _skippable_input(ev: InputEvent) -> bool:
	if _find_editor() == null and ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_F11:
		_toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return true
	return false


func _title() -> void:
	Clock.start_idle()
	rig.set_view("title")
	stage.set_performing(false)
	menu.show()
	start_button.text = "开始演奏    ↵"
	G.set_palette("title", true)
	stage.show_poster("KALIOPE", "一首只有铺底的歌", "num")


func _make_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 65
	add_child(layer)
	layer.add_child(menu)
	menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.add_child(start_button)
	start_button.focus_mode = Control.FOCUS_NONE
	start_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	start_button.anchor_top = 0.87
	start_button.anchor_bottom = 0.87
	start_button.offset_left = -175
	start_button.offset_right = 175
	start_button.offset_top = -42
	start_button.offset_bottom = 42
	start_button.add_theme_font_override("font", G.font("cn"))
	start_button.add_theme_font_size_override("font_size", 38)
	for state in ["normal", "hover", "pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = G.GOLD if state == "hover" else G.PAPER
		style.border_color = G.INK
		style.set_border_width_all(4)
		style.skew = Vector2(-0.15, 0)
		style.shadow_color = G.INK
		style.shadow_size = 1
		style.shadow_offset = Vector2(7, 7) if state != "pressed" else Vector2(1, 1)
		start_button.add_theme_stylebox_override(state, style)
		var key := "font_color" if state == "normal" else "font_%s_color" % state
		start_button.add_theme_color_override(key, G.INK)
	start_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	start_button.pressed.connect(_start)
	var hint := Label.new()
	hint.text = "空格跟主拍　·　点任意音轨加入演奏"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_font_override("font", G.font("cn"))
	hint.add_theme_font_size_override("font_size", 28)
	hint.add_theme_color_override("font_color", G.PAPER)
	hint.add_theme_color_override("font_outline_color", G.INK)
	hint.add_theme_constant_override("outline_size", 7)
	menu.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_left = -540
	hint.offset_right = 540
	hint.offset_top = -89
	hint.offset_bottom = -35


func _start() -> void:
	if performance != null:
		return
	if not Clock.has_song():
		start_button.text = "谱面或伴奏缺失"
		return
	menu.hide()
	performance = PerformanceScene.new()
	add_child(performance)
	performance.finished.connect(_finished)
	performance.start(rig, stage)


func _end_play() -> void:
	performance.close()
	performance = null


func _finished(completeness: float, hits: int) -> void:
	_end_play()
	rig.set_view("results")
	G.set_palette("results")
	stage.show_poster("%d%%" % roundi(completeness * 100), "主拍完成度  ·  合拍 %d 次" % hits, "num")
	stage.poster_sub.show()
	menu.show()
	start_button.text = "再演一次    ↵"


func _make_env() -> void:
	env = WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("14102B")
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_strength = 1.0
	e.glow_bloom = 0.08
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.environment = e
	add_child(env)


func _input(ev: InputEvent) -> void:
	var down: bool = ev is InputEventKey and ev.pressed and not ev.echo
	# 标谱器盖在最上层时，键盘先给它
	var editor := _find_editor()
	if editor != null:
		return
	# F11 切换窗口/全屏：编辑器、标题页、演奏中都生效，且不传给下面的逻辑
	if _skippable_input(ev):
		return
	if performance != null:
		if down and ev.keycode == KEY_ESCAPE:
			_end_play()
			_title()
		else:
			performance.play_input(ev)
		if ev is InputEventKey or ev is InputEventMouseButton:
			get_viewport().set_input_as_handled()
		return
	if ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_A and ev.pressed:
		_start()
		get_viewport().set_input_as_handled()
		return
	if not down:
		return
	if ev.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_start()
		get_viewport().set_input_as_handled()
	elif ev.keycode == KEY_ESCAPE:
		_title()
	else:
		var keys := ["title", "intro", "verse", "pre", "chorus", "bridge", "solo", "final", "outro"]
		var i := int(ev.keycode) - int(KEY_1)
		if i >= 0 and i < keys.size():
			G.set_palette(keys[i])
			G.punch(1.0)
			G.add_shake(0.4)


## ---------------------------- 导入歌曲 / 标谱 ----------------------------

func _pick_import() -> void:
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.title = "选择要导入的歌曲（wav 效果最好）"
	dlg.add_filter("*.wav,*.ogg,*.mp3", "音频文件")
	dlg.use_native_dialog = false
	dlg.size = Vector2i(1000, 680)
	var title_edit := LineEdit.new()
	title_edit.placeholder_text = "歌曲名（留空则用文件名）"
	var artist_edit := LineEdit.new()
	artist_edit.placeholder_text = "艺术家（可选）"
	var info := Label.new()
	info.text = "提示：wav 可以直接分析出建议谱面；ogg / mp3 会自动分析时长，谱面请到标谱器里标。"
	info.add_theme_font_override("font", G.font("cn"))
	info.add_theme_color_override("font_color", Color("8F8AA8"))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(title_edit)
	box.add_child(artist_edit)
	box.add_child(info)
	dlg.add_child(box)
	dlg.file_selected.connect(func(path: String):
		var t: String = title_edit.text.strip_edges()
		var a: String = artist_edit.text.strip_edges()
		var r := SongImport.import_file(path, t, a)
		dlg.queue_free()
		if bool(r.get("ok", false)):
			var id: String = r.get("id", "")
			_play_imported(id)
		else:
			start_button.text = "导入失败：%s" % r.get("error", "未知错误")
	)
	add_child(dlg)
	dlg.popup_centered_ratio(0.8)


func _play_imported(id: String) -> void:
	var chart := SongLibrary.load_chart(id)
	var audio := SongLibrary.audio_path(id)
	if audio == "":
		start_button.text = "这首歌没有音频文件"
		return
	_end_play()
	menu.hide()
	imported_id = id
	var perf := ChartPerformance.new()
	add_child(perf)
	perf.start(rig, stage, chart, audio)
	performance = perf
	perf.finished.connect(_imported_finished)


func play_imported(id: String) -> void:
	_play_imported(id)


func _find_editor() -> Node:
	for c in get_children():
		if c.get_script() == SongEditor:
			return c
	return null


func _imported_finished(completeness: float, hits: int) -> void:
	performance = null
	var id := imported_id
	imported_id = ""
	Clock.load_builtin()
	rig.set_view("results")
	G.set_palette("results")
	stage.show_poster("%d%%" % roundi(completeness * 100), "命中 %d 个音符" % hits, "num")
	_setup_title_buttons(id)


func _open_editor(id: String) -> void:
	if id == "":
		var songs := SongLibrary.list()
		if songs.is_empty():
			start_button.text = "还没有导入的歌曲，先点「导入歌曲」"
			return
		id = songs[0]["id"]
	var ed := SongEditor.new()
	ed.setup(id)
	add_child(ed)
	ed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _setup_title_buttons(replay_id: String = "") -> void:
	if overlay != null:
		overlay.queue_free()
	overlay = CanvasLayer.new()
	overlay.layer = 64
	add_child(overlay)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	col.alignment = BoxContainer.ALIGNMENT_END
	col.add_theme_constant_override("separation", 10)
	overlay.add_child(col)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)

	var songs := SongLibrary.list()
	var idx := 0
	var song_box := OptionButton.new()
	for s in songs:
		song_box.add_item("%s" % s.get("title", s["id"]), idx)
		idx += 1
	if idx > 0:
		row.add_child(song_box)

	for spec in [
		["导入歌曲", func(): _pick_import()],
		["游玩导入的歌", func():
			_play_index(songs, song_box.selected)],
		["标谱", func():
			var sel := song_box.selected if song_box.get_item_count() > 0 else -1
			if sel >= 0:
				_open_editor(str(songs[sel]["id"]))],
	]:
		var b := Button.new()
		b.text = spec[0]
		b.add_theme_font_override("font", G.font("cn"))
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(spec[1])
		row.add_child(b)


func _play_index(songs: Array, i: int) -> void:
	if i < 0 or i >= songs.size():
		return
	_play_imported(str(songs[i]["id"]))
