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
	var src := "user://editor_test_%d.wav" % Time.get_ticks_usec()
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
	check(not (main.get("actions_layer") as CanvasLayer).visible,
		"title overlay should be hidden while editing")
	check(not (main.get("menu") as Control).visible, "title menu should be hidden while editing")
	if ed == null:
		quit(1)
		return

	var board: Control = ed.get("_board")
	var sz := board.size
	print("board size=", sz)
	var head: float = ed.HEAD_W
	var cell_h: float = ed.call("_sub_h", 0)
	var y0: float = ed.call("_sub_mid", 0, 0)
	var y_lane1: float = ed.call("_sub_mid", 1, 0)
	for instrument in ed.LANE_NAMES.size():
		for action in PlayKeys.chart_action_count(instrument):
			var y: float = ed.call("_sub_mid", instrument, action)
			check(ed.call("_sub_at", y) == Vector2i(instrument, action),
				"every drawn sub-track center should resolve to the same hit target")
	# 让视窗覆盖 0–3 秒左右
	ed.call("seek", 1.5)

	# --- 左键单击空白 = 修正可见时间条（不新建） ---
	var click_x := lerpf(head + 40.0, head + (sz.x - head) * 0.3, 0.5)
	board.gui_input.emit(_mb(true, Vector2(click_x, y0)))
	board.gui_input.emit(_mb(false, Vector2(click_x, y0)))
	check(ed.lanes[0].size() == 0, "left click on empty lane must not create a note")
	var anchor_after: float = ed.call("_time_at", ed.call("_x_of", ed.get("view").anchor(), sz.x), sz.x)
	check(absf(anchor_after - float(ed.get("view").anchor())) < 0.001, "view anchor should stay self-consistent after click")

	# --- 右��单击空白 = 新建 tap ---
	var new_x := lerpf(head + 60.0, head + (sz.x - head) * 0.4, 0.5)
	var exp_t: float = ed.call("_time_at", new_x, sz.x)
	board.gui_input.emit(_mb_right(Vector2(new_x, y0)))
	var n0: int = ed.lanes[0].size()
	check(n0 == 1, "right click on empty lane should create a note, got %d" % n0)
	var note: Dictionary = ed.lanes[0][0] if n0 > 0 else {}
	var placed_t: float = float(note.get("t", -1.0))
	check(absf(placed_t - exp_t) < 0.002, "created note should sit exactly where you clicked (t=%.3f exp=%.3f)" % [placed_t, exp_t])
	check(int(note.get("sub", -1)) == 0, "created note should belong to the clicked sub-track")
	check(int(note.get("lane", -1)) == 0, "created note should carry its instrument lane")

	# --- 左键拖动音符：往右移 + 换子轨 ---
	ed.call("seek", 1.5)
	var x0: float = ed.call("_x_of", placed_t, sz.x)
	board.gui_input.emit(_mb(true, Vector2(x0 + 1, y0)))
	var mm := InputEventMouseMotion.new()
	# 不按 Shift：只换子轨（同一条乐器轨里第 2 条子轨）；x 不移动，保持时间不变
	mm.position = Vector2(x0 + 1, y0 + cell_h)
	board.gui_input.emit(mm)
	board.gui_input.emit(_mb(false, mm.position))
	var lanes_sizes: Array = ed.lanes.map(func(a): return a.size())
	check(lanes_sizes[0] == 1 and lanes_sizes[1] == 0, "drag without Shift stays in the same lane, lanes=%s" % [lanes_sizes])
	var moved_t: float = float(ed.lanes[0][0]["t"]) if ed.lanes[0].size() > 0 else -1.0
	check(absf(moved_t - placed_t) < 0.002, "vertical drag keeps the time (%f -> %f)" % [placed_t, moved_t])
	check(ed.lanes[0].size() > 0 and int(ed.lanes[0][0].get("sub", -1)) == 1, "vertical drag within the lane changes the sub-track (action)")
	# Shift+拖动：换乐器轨
	var x1: float = ed.call("_x_of", moved_t, sz.x)
	var sp := _mb(true, Vector2(x1 + 1, y0 + cell_h))
	sp.shift_pressed = true
	board.gui_input.emit(sp)
	var mm2 := InputEventMouseMotion.new()
	mm2.shift_pressed = true
	mm2.position = Vector2(x1 + 1, y_lane1)
	board.gui_input.emit(mm2)
	var another_motion := mm2.duplicate() as InputEventMouseMotion
	board.gui_input.emit(another_motion)
	var sr := _mb(false, mm2.position)
	sr.shift_pressed = true
	board.gui_input.emit(sr)
	check(ed.lanes[0].size() == 0 and ed.lanes[1].size() == 1, "Shift+drag moves the note to another instrument lane")

	# --- 撤销 / 重做 ---
	ed.call("_undo")
	print("  after undo: lanes=", ed.lanes.map(func(a): return a.size()), " t=", ed.lanes[0].map(func(n): return n["t"]) if ed.lanes[0].size() > 0 else [], " placed_t=", placed_t)
	check(ed.lanes[0].size() == 1 and ed.lanes[1].size() == 0 and absf(float(ed.lanes[0][0]["t"]) - placed_t) < 0.002,
		"undo should revert the Shift+drag")
	ed.call("_redo")
	check(ed.lanes[0].size() == 0 and ed.lanes[1].size() == 1, "redo should re-apply the Shift+drag")

	# --- 右键点音符 = 删除 ---
	var now_note: Dictionary = ed.lanes[1][0]
	var nx: float = ed.call("_x_of", float(now_note["t"]), sz.x)
	# Shift 只切乐器，音符继续留在动作 2。
	var note_y: float = ed.call("_sub_mid", 1, int(now_note["sub"]))
	board.gui_input.emit(_mb_right(Vector2(nx, note_y)))
	check(ed.lanes[1].size() == 0, "right click on a note deletes it")
	# 回到第一条乐器轨
	ed.set("lane", 0)
	ed.call("seek", 1.5)

	# --- 左键拖动空白 = 平移时间窗 ---
	var before_start: float = ed.get("view").view_start()
	var pan_x := sz.x * 0.6
	board.gui_input.emit(_mb(true, Vector2(pan_x, y0)))
	var m2 := InputEventMouseMotion.new()
	m2.position = Vector2(pan_x - 200.0, y0)
	board.gui_input.emit(m2)
	board.gui_input.emit(_mb(false, m2.position))
	check(absf(ed.get("view").view_start() - before_start) > 0.1, "dragging the empty area should pan the timeline")
	check(ed.lanes[0].size() == 0 and ed.lanes[1].size() == 0, "panning must not create or delete notes")

	ed.call("seek", 1.5)
	# --- 键盘 A / S / D 写动作 1/2/3：落在当前乐器轨的三个子轨上 ---
	for k in [KEY_A, KEY_S, KEY_D]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.pressed = true
		ed.call("_unhandled_key_input", ev)
	var subs := {}
	for n in ed.lanes[0]:
		subs[int(n.get("sub", -1))] = true
	check(ed.lanes[0].size() == 3 and subs.size() == 3, "keyboard A/S/D should mark actions 1/2/3 on the current lane, lanes=%s subs=%s" % [ed.lanes.map(func(a): return a.size()), subs])

	# 钢琴只有两行，A/S/D 里的 D 不能写第三种动作。
	ed.set("lane", 2)
	var invalid := InputEventKey.new()
	invalid.keycode = KEY_D
	invalid.pressed = true
	ed.call("_unhandled_key_input", invalid)
	check(ed.lanes[2].is_empty(), "keys lane must reject the nonexistent third action")

	# --- 保存 → 重新读取 ---
	ed.call("_save")
	var reloaded := SongLibrary.load_chart(id)
	check((reloaded["lanes"][0] as Array).size() == 3, "saved chart should keep lane 0 notes")
	check((reloaded["lanes"][0][0] as Dictionary).has("sub"), "saved notes should keep their action (sub) id")
	check(reloaded.has("grid"), "saved chart should remember the grid setting")
	print("saved lanes=", [reloaded["lanes"][0].size(), reloaded["lanes"][1].size(), reloaded["lanes"][2].size()])

	# --- Esc 关闭 → 主菜单恢复 ---
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	ed.call("_unhandled_key_input", esc)
	await process_frame
	check(main.call("_find_editor") == null, "Esc should close the editor")
	check((main.get("actions_layer") as CanvasLayer).visible,
		"title overlay should be visible again after closing")
	check((main.get("menu") as Control).visible, "title menu should be visible again after closing")

	print("failures: ", failures)
	SongLibrary.delete(id)
	DirAccess.remove_absolute(src)
	main.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)


func _mb_right(pos: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_RIGHT
	e.pressed = true
	e.position = pos
	return e


func _mb(down: bool, pos: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = pos
	return e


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
