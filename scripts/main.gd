extends Node
## 主场景：连接舞台、镜头和界面，驱动演奏流程。

const UI := preload("res://scripts/ui/ui_kit.gd")
const SongSeparate := preload("res://scripts/song/song_separate.gd")
const PlayKeys := preload("res://scripts/core/play_keys.gd")
const SongImport := preload("res://scripts/song/song_import.gd")
const SongLibrary := preload("res://scripts/song/song_library.gd")

signal concert_grip_feedback(hand: String, state: String, strength: float)

const FinalTrack := preload("res://scripts/game/final_track_performance.gd")
const PerformanceScene := preload("res://scripts/game/performance.gd")
const ChartPerformance := preload("res://scripts/game/chart_performance.gd")
const SongEditor := preload("res://scripts/editor/song_editor.gd")
const SongImportDialog := preload("res://scenes/ui/song_import.tscn")

var performance: Node3D
var imported_id := ""
var _songs: Array
var _title_final := true
var _replay_imported_id := ""

@onready var stage: Stage = $Stage
@onready var rig: CamRig = $CameraRig
@onready var menu: Control = $TitleUI/TitleLayer/Menu
@onready var actions_layer: CanvasLayer = $TitleUI/ActionsLayer
@onready var song_box: OptionButton = $TitleUI/ActionsLayer/Actions/Songs
@onready var start_button: Button = $TitleUI/TitleLayer/Menu/Start
@onready var hint: Label = $TitleUI/TitleLayer/Menu/Hint
@onready var _start_label := start_button.text


func _ready() -> void:
	get_window().title = "Kaliope"
	_go_fullscreen()
	stage.rig = rig
	start_button.pressed.connect(_start_selected)
	var actions := actions_layer.get_node("Actions")
	var credits := actions_layer.get_node("CreditsDialog") as AcceptDialog
	actions.get_node("Credits").pressed.connect(func(): credits.popup_centered(Vector2i(680, 220)))
	actions.get_node("Original").pressed.connect(_start)
	actions.get_node("Import").pressed.connect(_pick_import)
	actions.get_node("PlayImported").pressed.connect(_play_selected)
	actions.get_node("ChartEditor").pressed.connect(_edit_selected)
	_title()
	refresh_song_list()
	var session := _bus("GameSession")
	if session != null and str(session.get("start_imported")) != "":
		var want: String = str(session.get("start_imported"))
		session.set("start_imported", "")
		_play_imported(want)


## 默认铺满显示器（无边框窗口，不独占显示），F11 在两种模式间切换。
func _go_fullscreen() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("movie"):
		return
	var w := get_window()
	w.mode = Window.MODE_FULLSCREEN
	w.borderless = true
	# 高 DPI 与窗口模式共用同一套逻辑画布。
	await get_tree().process_frame
	w.content_scale_size = Vector2i(1920, 1080)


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
		w.content_scale_size = Vector2i(1920, 1080)


## F11 在任何界面都能切换窗口/全屏（包括标谱器），且不再传给下面的逻辑
## F9 / F10 降低 / 提高 3D 渲染分辨率（调试卡顿时快速试）
func _skippable_input(ev: InputEvent) -> bool:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.keycode:
			KEY_F11:
				_toggle_fullscreen()
				get_viewport().set_input_as_handled()
				return true
			KEY_F9:
				_step_render_scale(-0.1)
				get_viewport().set_input_as_handled()
				return true
			KEY_F10:
				_step_render_scale(0.1)
				get_viewport().set_input_as_handled()
				return true
	return false


## 3D 渲染分辨率缩放（0.5–1.0）。调低可显著降低核显负担、缓解卡顿。
var render_scale := 1.0

func _step_render_scale(delta: float) -> void:
	render_scale = clampf(snappedf(render_scale + delta, 0.1), 0.5, 1.0)
	var vp := get_viewport()
	vp.scaling_3d_scale = render_scale
	_notice("3D 渲染分辨率 %d%%（F9 降 / F10 升）" % int(render_scale * 100.0))


func _title() -> void:
	_bus("Clock").start_idle()
	rig.set_view("title")
	stage.set_performing(false)
	stage.set_look(stage.title_look)
	menu.show()
	actions_layer.show()
	_title_final = true
	_replay_imported_id = ""
	start_button.text = _start_label
	hint.text = "空格接同拍 · 1–8 分别演奏"
	G.set_palette("title", true)
	stage.show_poster("KALIOPE", "最终音轨 · 现场接棒")


func _start_selected() -> void:
	if _replay_imported_id != "":
		_play_imported(_replay_imported_id)
	elif _title_final:
		_start_final()
	else:
		_start()


func _start_final() -> void:
	if performance != null:
		return
	var take := FinalTrack.new()
	add_child(take)
	performance = take
	take.finished.connect(_final_finished)
	take.grip_feedback.connect(concert_grip_feedback.emit)
	menu.hide()
	actions_layer.hide()
	if not take.start(rig, stage):
		_end_play()
		_title()
		_notice("最终音轨尚未导入。请先在 Godot 中完成资源导入。")


func feed_grip_event(event: Dictionary) -> bool:
	return performance.feed_grip(event) if performance is FinalTrack else false


func _final_finished(completeness: float, hits: int) -> void:
	var count: int = performance.cue_count() if performance is FinalTrack else 0
	_show_result(completeness, "最终音轨 · 接棒 %d / %d" % [hits, count], true)


func _start() -> void:
	if performance != null:
		return
	if not _bus("Clock").has_song():
		start_button.text = "谱面或伴奏缺失"
		return
	menu.hide()
	actions_layer.hide()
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
	_show_result(completeness, "主拍完成度  ·  合拍 %d 次" % hits, false)


func _show_result(completeness: float, caption: String, final_track: bool) -> void:
	_end_play()
	rig.set_view("results")
	G.set_palette("results")
	stage.set_look(stage.results_look)
	stage.show_poster("%d%%" % roundi(completeness * 100), caption, completeness)
	_title_final = final_track
	_replay_imported_id = ""
	if final_track:
		hint.text = "空格接同拍 · 1–8 分别演奏"
	else:
		hint.text = PlayKeys.hint_builtin()
	menu.show()
	actions_layer.show()
	start_button.text = "再演一次    ↵"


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
		_start_selected()
		get_viewport().set_input_as_handled()
		return
	if not down:
		return
	if ev.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		_start_selected()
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
	var dlg := SongImportDialog.instantiate() as FileDialog
	dlg.get_ok_button().theme_type_variation = &"PrimaryButton"
	dlg.canceled.connect(dlg.queue_free)
	dlg.file_selected.connect(func(path: String):
		dlg.queue_free()
		_confirm_import(path))
	add_child(dlg)
	dlg.popup_centered_ratio(0.8)


## 第二步：填标题 / 艺术家再导入。FileDialog 里塞输入框会被文件列表盖住，分成两步更稳。
func _confirm_import(path: String) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "导入歌曲"
	dlg.ok_button_text = "导入"
	dlg.cancel_button_text = "取消"
	dlg.get_ok_button().theme_type_variation = &"PrimaryButton"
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
	file_lbl.add_theme_color_override("font_color", UI.fade(UI.PAPER, 0.68))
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
	info.add_theme_color_override("font_color", UI.fade(UI.PAPER, 0.68))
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
		refresh_song_list(id)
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
	actions_layer.hide()
	menu.hide()
	imported_id = id
	stage.show_poster("KALIOPE", "正在准备音轨与谱面")
	var perf := ChartPerformance.new()
	add_child(perf)
	performance = perf
	perf.finished.connect(_imported_finished)
	var started := await perf.start(rig, stage, chart, audio)
	if performance != perf:
		return
	if not started:
		_end_play()
		_notice("这首歌的音频无法解码，请换一个文件重新导入")
		_leave_imported()


## 导入演奏退出或启动失败后恢复标题界面。
func _leave_imported() -> void:
	imported_id = ""
	_title()


func _bus(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _notice(text: String) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "提示"
	dlg.ok_button_text = "确定"
	dlg.get_ok_button().theme_type_variation = &"PrimaryButton"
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
	var id := imported_id
	_replay_imported_id = id
	performance = null
	imported_id = ""
	rig.set_view("results")
	G.set_palette("results")
	stage.set_look(stage.results_look)
	stage.show_poster("%d%%" % roundi(completeness * 100), "命中 %d 个音符" % hits, completeness)
	menu.show()
	actions_layer.show()
	start_button.text = "再演一次    ↵"
	hint.text = PlayKeys.hint_imported()
	refresh_song_list(id)


func _open_editor(id: String) -> void:
	if _find_editor() != null:
		return
	if id == "":
		var songs := SongLibrary.list()
		if songs.is_empty():
			_notice("还没有导入的歌曲，先点「导入歌曲」")
			return
		id = songs[0]["id"]
	menu.hide()
	actions_layer.hide()
	G.editor_covering = true
	stage.set_editor_covered(true)
	$Post.hide()
	var ed := SongEditor.new()
	add_child(ed)
	ed.setup(id)
	ed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## 标谱器关闭后由 SongEditor 调用。
func _editor_closed() -> void:
	G.editor_covering = false
	stage.set_editor_covered(false)
	$Post.show()
	actions_layer.show()
	menu.show()


func refresh_song_list(selected_id := "") -> void:
	if selected_id.is_empty() and song_box.selected >= 0:
		selected_id = str(_songs[song_box.selected]["id"])
	_songs = SongLibrary.list()
	song_box.clear()
	for song: Dictionary in _songs:
		song_box.add_item(str(song.get("title", song["id"])))
		if str(song["id"]) == selected_id:
			song_box.select(song_box.item_count - 1)
	song_box.visible = not _songs.is_empty()


func _play_selected() -> void:
	if song_box.selected < 0:
		_notice("还没有导入的歌曲，先点「导入歌曲」")
		return
	_play_imported(str(_songs[song_box.selected]["id"]))


func _edit_selected() -> void:
	_open_editor(str(_songs[song_box.selected]["id"]) if song_box.selected >= 0 else "")
