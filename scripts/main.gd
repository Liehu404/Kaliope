extends Node
## 主场景：连接舞台、镜头和界面，驱动演奏流程。

const PerformanceScene := preload("res://scripts/game/performance.gd")
const ChartPerformance := preload("res://scripts/game/chart_performance.gd")
const SongImportDialog := preload("res://scenes/ui/song_import.tscn")
const SongEditor := preload("res://scripts/editor/song_editor.gd")

var performance: Node3D
@onready var stage: Stage = $Stage
@onready var rig: CamRig = $CameraRig
@onready var menu: Control = $TitleUI/TitleLayer/Menu
@onready var start_button: Button = $TitleUI/TitleLayer/Menu/Start
@onready var song_box: OptionButton = $TitleUI/ActionsLayer/Actions/Songs
@onready var _start_label := start_button.text

var _songs: Array


func _ready() -> void:
	get_window().title = "Kaliope"
	stage.rig = rig
	start_button.pressed.connect(_start)
	var actions := $TitleUI/ActionsLayer/Actions
	actions.get_node("Import").pressed.connect(_pick_import)
	actions.get_node("PlayImported").pressed.connect(_play_selected)
	actions.get_node("ChartEditor").pressed.connect(_edit_selected)
	_title()
	refresh_song_list()
	if GameSession.start_imported != "":
		var want := GameSession.start_imported
		GameSession.start_imported = ""
		_play_imported(want)


func _title() -> void:
	Clock.start_idle()
	rig.set_view("title")
	stage.set_performing(false)
	stage.set_look(stage.title_look)
	menu.show()
	$TitleUI/ActionsLayer.show()
	start_button.text = _start_label
	G.set_palette("title", true)
	stage.show_poster(stage.title_text, stage.subtitle_text, "num")


func _start() -> void:
	if performance != null:
		return
	if not Clock.has_song():
		start_button.text = "谱面或伴奏缺失"
		return
	menu.hide()
	$TitleUI/ActionsLayer.hide()
	performance = PerformanceScene.new()
	add_child(performance)
	performance.finished.connect(_finished)
	performance.start(rig, stage)


func _end_play() -> void:
	if performance != null:
		performance.close()
		performance = null


func _finished(completeness: float, hits: int) -> void:
	_end_play()
	rig.set_view("results")
	G.set_palette("results")
	stage.set_look(stage.results_look)
	stage.show_poster("%d%%" % roundi(completeness * 100), "主拍完成度  ·  合拍 %d 次" % hits, "num")
	stage.poster_sub.show()
	menu.show()
	$TitleUI/ActionsLayer.show()
	start_button.text = "再演一次    ↵"


func _input(ev: InputEvent) -> void:
	var down: bool = ev is InputEventKey and ev.pressed and not ev.echo
	# 标谱器盖在最上层时，键盘先给它
	var editor := _find_editor()
	if editor != null:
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
	var dlg := SongImportDialog.instantiate() as FileDialog
	var title_edit: LineEdit = dlg.get_node("SongDetails/Title")
	var artist_edit: LineEdit = dlg.get_node("SongDetails/Artist")
	dlg.canceled.connect(dlg.queue_free)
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
	$TitleUI/ActionsLayer.hide()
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
	$TitleUI/ActionsLayer.show()
	performance = null
	Clock.load_builtin()
	rig.set_view("results")
	G.set_palette("results")
	stage.set_look(stage.results_look)
	stage.show_poster("%d%%" % roundi(completeness * 100), "命中 %d 个音符" % hits, "num")
	refresh_song_list()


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


func refresh_song_list() -> void:
	_songs = SongLibrary.list()
	song_box.clear()
	for song: Dictionary in _songs:
		song_box.add_item(str(song.get("title", song["id"])))
	song_box.visible = not _songs.is_empty()


func _play_selected() -> void:
	if song_box.selected >= 0:
		_play_imported(str(_songs[song_box.selected]["id"]))


func _edit_selected() -> void:
	if song_box.selected >= 0:
		_open_editor(str(_songs[song_box.selected]["id"]))
