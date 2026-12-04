extends SceneTree
## 无头验证标谱器：构建界面、键盘/鼠标放置、拖动改时间换轨、右键删除、撤销重做、
## Esc 关闭后主菜单恢复，并写回 chart.json。
##
## 注意：无头测试没有 autoload，先按名字把 G / Clock / GameSession 挂到 /root。

var failures: Array[String] = []
var main: Node


func check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
		print("  ✗ ", msg)


func _init() -> void:
	var g_node: Node = load("res://scripts/core/g.gd").new()
	g_node.name = "G"
	get_root().add_child(g_node)
	await process_frame
	var c_node: Node = load("res://scripts/core/clock.gd").new()
	c_node.name = "Clock"
	get_root().add_child(c_node)
	await process_frame
	var s_node: Node = load("res://scripts/game/game_session.gd").new()
	s_node.name = "GameSession"
	get_root().add_child(s_node)
	await process_frame

	var wav := _make_wav(6)
	var src := "user://editor_test.wav"
	wav.save_to_wav(src)
	var r := SongImport.import_file(src, "编辑器测试", "")
	check(bool(r.get("ok", false)), "import failed")
	var id: String = str(r.get("id", ""))
	# 合成 wav 会被自动分析出一堆候选音符；这里清空，只测标谱器本身的交互
	var clean := SongLibrary.load_chart(id)
	clean["lanes"] = [[], [], []]
	SongLibrary.save_chart(id, clean)
	print("imported id=", id)

	# 打开主场景，再走真实的「标谱」入口
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	get_root().add_child(main)
	await process_frame
	main.call("_open_editor", id)
	await process_frame
	await process_frame
	var ed: Node = main.call("_find_editor")
	check(ed != null, "editor did not open")
	check(main.get("overlay") == null or not (main.get("overlay") as CanvasLayer).visible,
		"title overlay should be hidden while editing")
	check(not (main.get("menu") as Control).visible, "title menu should be hidden while editing")
	if ed == null:
		quit(1)
		return

	var tl: Control = ed.get("_tl")
	var sz := tl.size
	print("timeline size=", sz)
	var lane_h := sz.y / 3.0

	# --- 单击空白 = 放音符 ---
	var click_x := lerpf(176.0, sz.x, 0.5)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(click_x, lane_h * 0.5)
	tl.gui_input.emit(press)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = press.position
	tl.gui_input.emit(release)
	var n0: int = ed.lanes[0].size()
	check(n0 == 1, "click on empty timeline should place a note, got %d" % n0)
	var placed_t: float = float(ed.lanes[0][0]["t"]) if n0 > 0 else -1.0
	print("placed note t=", placed_t)

	# --- 拖动音符：往右移 + 换到第二轨 ---
	var x0: float = ed._x_of(placed_t, sz.x)
	var d_press := InputEventMouseButton.new()
	d_press.button_index = MOUSE_BUTTON_LEFT
	d_press.pressed = true
	d_press.position = Vector2(x0 + 1, lane_h * 0.5)
	tl.gui_input.emit(d_press)
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(x0 + 80, lane_h * 1.5)
	tl.gui_input.emit(mm)
	var d_rel := InputEventMouseButton.new()
	d_rel.button_index = MOUSE_BUTTON_LEFT
	d_rel.pressed = false
	d_rel.position = mm.position
	tl.gui_input.emit(d_rel)
	check(ed.lanes[0].size() == 0 and ed.lanes[1].size() == 1,
		"drag should move the note to lane 1, lanes=%s" % [ed.lanes.map(func(a): return a.size())])
	var moved_t: float = float(ed.lanes[1][0]["t"]) if ed.lanes[1].size() > 0 else -1.0
	check(moved_t > placed_t, "drag should push the note later in time (%f -> %f)" % [placed_t, moved_t])

	# --- 撤销 / 重做 ---
	ed.call("undo")
	check(ed.lanes[0].size() == 1 and ed.lanes[1].size() == 0, "undo should revert the drag")
	ed.call("_redo")
	check(ed.lanes[0].size() == 0 and ed.lanes[1].size() == 1, "redo should re-apply the drag")

	# --- 右键删除 ---
	var rm := InputEventMouseButton.new()
	rm.button_index = MOUSE_BUTTON_RIGHT
	rm.pressed = true
	rm.position = Vector2(ed._x_of(moved_t, sz.x), lane_h * 1.5)
	tl.gui_input.emit(rm)
	check(ed.lanes[1].size() == 0, "right click should delete the note under the cursor")

	# --- 键盘放置：D / F / J ---
	for k in [KEY_D, KEY_F, KEY_J]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.pressed = true
		ed.call("_unhandled_key_input", ev)
	check(ed.lanes[0].size() == 1 and ed.lanes[1].size() == 1 and ed.lanes[2].size() == 1,
		"keyboard D/F/J should add one note per lane, lanes=%s" % [ed.lanes.map(func(a): return a.size())])

	# --- 保存 → 重新读取 ---
	ed.call("_save")
	var reloaded := SongLibrary.load_chart(id)
	check((reloaded["lanes"][0] as Array).size() == 1, "saved chart should keep lane 0 notes")
	check(reloaded.has("grid"), "saved chart should remember the grid setting")
	print("saved lanes=", [reloaded["lanes"][0].size(), reloaded["lanes"][1].size(), reloaded["lanes"][2].size()])

	# --- Esc 关闭 → 主菜单恢复 ---
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	ed.call("_unhandled_key_input", esc)
	await process_frame
	check(main.call("_find_editor") == null, "Esc should close the editor")
	check(main.get("overlay") == null or (main.get("overlay") as CanvasLayer).visible,
		"title overlay should be visible again after closing")
	check((main.get("menu") as Control).visible, "title menu should be visible again after closing")

	print("failures: ", failures)
	_cleanup_test_songs()
	SongLibrary.delete(id)
	DirAccess.remove_absolute(src)
	main.queue_free()
	quit(0 if failures.is_empty() else 1)


func _make_wav(sec: float) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.stereo = false
	var n := int(22050 * sec)
	var b := PackedByteArray()
	b.resize(n * 2)
	for i in n:
		var t := float(i) / 22050.0
		var ph := fmod(t, 0.5)
		var v := 0.0
		if ph < 0.07:
			v = sin(TAU * 75.0 * t) * exp(-ph * 45.0) * 0.95
		b.encode_s16(i * 2, int(v * 32767.0))
	wav.data = b
	return wav


## 无头测试不会走引擎退出流程，user:// 下的测试曲目和分离目录要自己清
func _cleanup_test_songs() -> void:
	var dir := DirAccess.open("user://songs")
	if dir == null:
		return
	for name in dir.get_directories():
		if name.begins_with("游玩测试") or name.begins_with("编辑器测试") or name == "nonexistent":
			SongLibrary.delete(name)
