extends Node3D
## 主场景：搭起 3D 舞台、相机、后处理，并驱动屏幕流程。

const SongSeparate := preload("res://scripts/song/song_separate.gd")
const PlayKeys := preload("res://scripts/core/play_keys.gd")
const SongImport := preload("res://scripts/song/song_import.gd")
const SongLibrary := preload("res://scripts/song/song_library.gd")
# 显式引用 autoload 保证在测试（无 autoload）里也能静态解析
const ClockScript := preload("res://scripts/core/clock.gd")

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
	var session := _bus("GameSession")
	if session != null and str(session.get("start_imported")) != "":
		var want: String = str(session.get("start_imported"))
		session.set("start_imported", "")
		_play_imported(want)


## 默认铺满显示器（无边框窗口，不独占显示），F11 在两种模式间切换。
func _go_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var w := get_window()
	w.mode = Window.MODE_FULLSCREEN
	w.borderless = true
	# 设成 FULLSCREEN 之后 w.size 还是旧值（窗口管理器下一帧才改），
	# 直接读会得到 1920×1080，画面就按 16:9 塞在 3:2 屏里。等一帧再按实际屏幕尺寸渲染。
	await get_tree().process_frame
	w.content_scale_size = DisplayServer.screen_get_size(w.current_screen)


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
		await get_tree().process_frame
		w.content_scale_size = DisplayServer.screen_get_size(w.current_screen)


## F11 在任何界面都能切换窗口/全屏（包括标谱器），且不再传给下面的逻辑
func _skippable_input(ev: InputEvent) -> bool:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_F11:
		_toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return true
	return false


func _title() -> void:
	_bus("Clock").start_idle()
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
	hint.text = PlayKeys.hint_builtin()
	hint.name = "Hint"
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
	if not _bus("Clock").has_song():
		start_button.text = "谱面或伴奏缺失"
		return
	menu.hide()
	performance = PerformanceScene.new()
	add_child(performance)
	performance.finished.connect(_finished)
	performance.start(rig, stage)


func _end_play() -> void:
	# performance 为空是常态（标题页点「游玩导入的歌」之前还没演过内置曲目），
	# 这里曾经无条件调用 .close()，直接抛 SCRIPT ERROR，导入的歌就永远起不来。
	if performance != null and is_instance_valid(performance):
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
	# F11 切换窗口/全屏：编辑器、标题页、演奏中都生效，且不传给下面的逻辑
	if _skippable_input(ev):
		return
	# 标谱器打开时其它输入都归它（Esc 也已由 SongEditor 处理）
	if _find_editor() != null:
		return
	if performance != null:
		if down and ev.keycode == KEY_ESCAPE:
			var was_imported := imported_id != ""
			_end_play()
			if was_imported:
				_leave_imported()
			else:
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
	dlg.title = "选择要导入的歌曲（wav / ogg / mp3）"
	dlg.add_filter("*.wav,*.ogg,*.mp3", "音频文件")
	dlg.use_native_dialog = false
	dlg.size = Vector2i(1000, 680)
	add_child(dlg)
	dlg.popup_centered_ratio(0.8)
	dlg.file_selected.connect(func(path: String):
		dlg.queue_free()
		_confirm_import(path))


## 第二步：填标题 / 艺术家再导入。FileDialog 里塞输入框会被文件列表盖住，分成两步更稳。
func _confirm_import(path: String) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "导入歌曲"
	dlg.ok_button_text = "导入"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var box_pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		box_pad.add_theme_constant_override("margin_" + side, 16)
	box_pad.add_child(box)
	dlg.add_child(box_pad)

	var file_lbl := Label.new()
	file_lbl.text = path.get_file()
	file_lbl.add_theme_font_override("font", G.font("cn"))
	file_lbl.add_theme_color_override("font_color", Color("8F8AA8"))
	box.add_child(file_lbl)

	var title_edit := LineEdit.new()
	title_edit.placeholder_text = "歌曲名（留空则用文件名）"
	title_edit.text = path.get_file().get_basename()
	title_edit.custom_minimum_size = Vector2(420, 40)
	box.add_child(title_edit)
	var artist_edit := LineEdit.new()
	artist_edit.placeholder_text = "艺术家（可选）"
	artist_edit.custom_minimum_size = Vector2(420, 40)
	box.add_child(artist_edit)
	var info := Label.new()
	info.text = "导入后会在后台自动分离鼓 / 贝斯 / 其他声部，标谱时可以按轨听。
分离完成前先用合成音色。"
	info.add_theme_font_override("font", G.font("cn"))
	info.add_theme_color_override("font_color", Color("8F8AA8"))
	box.add_child(info)

	add_child(dlg)
	dlg.popup_centered()
	dlg.confirmed.connect(func():
		var r := SongImport.import_file(path, title_edit.text.strip_edges(), artist_edit.text.strip_edges())
		dlg.queue_free()
		if not bool(r.get("ok", false)):
			_notice("导入失败：%s" % r.get("error", "未知错误"))
			return
		var id: String = r.get("id", "")
		SongSeparate.start_async(id)
		_setup_title_buttons()
		_notice("已导入「%s」。分离在后台进行，可以先点「标谱」开始标。" % id)
	)
	dlg.canceled.connect(dlg.queue_free)


func _play_imported(id: String) -> void:
	var chart := SongLibrary.load_chart(id)
	var audio := SongLibrary.audio_path(id)
	if audio == "":
		_notice("这首歌没有音频文件，请重新导入")
		return
	_end_play()
	if overlay != null:
		overlay.visible = false
	menu.hide()
	imported_id = id
	var perf := ChartPerformance.new()
	add_child(perf)
	performance = perf
	perf.finished.connect(_imported_finished)
	if not await perf.start(rig, stage, chart, audio):
		_notice("这首歌的音频无法解码，请换一个文件重新导入")
		_leave_imported()


## 导入演奏退出（Esc / 失败 / 结束）后，把标题界面恢复成可用状态
func _leave_imported() -> void:
	performance = null
	imported_id = ""
	_bus("Clock").load_builtin()
	rig.set_view("title")
	G.set_palette("title")
	stage.show_poster("KALIOPE", "一首只有铺底的歌", "num")
	menu.show()
	start_button.text = "开始演奏    ↵"
	_setup_title_buttons()


func _bus(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _notice(text: String) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "提示"
	dlg.dialog_text = text
	add_child(dlg)
	dlg.popup_centered()
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)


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
	_bus("Clock").load_builtin()
	rig.set_view("results")
	G.set_palette("results")
	stage.show_poster("%d%%" % roundi(completeness * 100), "命中 %d 个音符" % hits, "num")
	stage.poster_sub.show()
	menu.show()
	start_button.text = "再演一次    ↵"
	var h := menu.get_node_or_null("Hint")
	if h != null:
		(h as Label).text = PlayKeys.hint_imported()
	_setup_title_buttons(id)


func _open_editor(id: String) -> void:
	if _find_editor() != null:
		return
	if id == "":
		var songs := SongLibrary.list()
		if songs.is_empty():
			_notice("还没有导入的歌曲，先点「导入歌曲」")
			return
		id = songs[0]["id"]
	# 标谱器要盖在舞台和标题按钮上面，并且能拿到鼠标：隐藏标题菜单与 overlay
	menu.hide()
	if overlay != null:
		overlay.visible = false
	if _bus("G") != null:
		_bus("G").set("editor_covering", true)
	# 舞台被标谱器完全盖住：先关掉 3D 渲染，标谱器只留平面绘制，帧率顶到刷新率。
	# 镜头对着空处，整个 3D 场景被视锥裁掉，不产生绘制调用。
	if stage != null:
		stage.visible = false
	if rig != null:
		rig.set("sway", 0.0)
		rig.set_view("blank", true)
	var ed := SongEditor.new()
	add_child(ed)
	ed.setup(id)
	ed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## 标谱器关闭后由 SongEditor 调用
func _editor_closed() -> void:
	if _bus("G") != null:
		_bus("G").set("editor_covering", false)
	if stage != null:
		stage.visible = true
	if rig != null:
		rig.set("sway", 1.0)
		rig.set_view("title", true)
	_setup_title_buttons()
	if overlay != null:
		overlay.visible = true
	menu.show()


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
	if songs.is_empty():
		_notice("还没有导入的歌曲，先点「导入歌曲」")
		return
	if i < 0 or i >= songs.size():
		_notice("先在左边的下拉框里选一首歌")
		return
	_play_imported(str(songs[i]["id"]))
