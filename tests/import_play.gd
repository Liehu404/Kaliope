extends SceneTree
## 导入 → 游玩导入的歌：覆盖之前崩掉的那条路径。
##
##   1. performance 为空时调用 _end_play() 不再抛错（主程序的 SCRIPT ERROR 根因）
##   2. ChartPerformance.start() 能在 headless 下拿到非空音频流并返回 true
##   3. 鼠标点击轨 / 键盘 D F J 都能判中，hits > 0
##   4. close() 后 Clock 回到 builtin
##   5. 缺音频的谱面 start() 返回 false 而不是崩溃

var failures: Array[String] = []


func check(ok: bool, msg: String) -> void:
	if not ok:
		failures.append(msg)
		print("  ✗ ", msg)


var clock: Node


func _init() -> void:
	# 无头测试没有 autoload 实例：手动挂上 main.gd / chart_performance 需要的单例。
	# 注意节点名必须和 autoload 名一致，GDScript 里的 "G" / "Clock" 是按名字解析的。
	var g_node: Node = load("res://scripts/core/g.gd").new()
	g_node.name = "G"
	get_root().add_child(g_node)
	await process_frame
	var c_node: Node = load("res://scripts/core/clock.gd").new()
	c_node.name = "Clock"
	get_root().add_child(c_node)
	var s_node: Node = load("res://scripts/game/game_session.gd").new()
	s_node.name = "GameSession"
	get_root().add_child(s_node)
	var wav := _make_wav(6)
	var src := "user://play_test.wav"
	wav.save_to_wav(src)

	var r := SongImport.import_file(src, "游玩测试", "")
	check(bool(r.get("ok", false)), "import failed: %s" % r.get("error", ""))
	var id: String = str(r.get("id", ""))
	print("imported id=", id, " audio=", SongLibrary.audio_path(id))

	# 手写一个小谱面：三轨各两个水平均分布的 tap，0.5s 与 2.5s
	var chart := SongLibrary.load_chart(id)
	chart["lanes"] = [[{"t": 0.5, "dur": 0.25, "type": "tap"}, {"t": 2.5, "dur": 0.25, "type": "tap"}],
		[{"t": 0.5, "dur": 0.25, "type": "tap"}, {"t": 2.5, "dur": 0.25, "type": "tap"}],
		[{"t": 0.5, "dur": 0.25, "type": "tap"}, {"t": 2.5, "dur": 0.25, "type": "tap"}]]
	chart["length"] = 6.0
	SongLibrary.save_chart(id, chart)

	# --- main.gd 的路径：performance 为空时 _end_play 不应抛错 ---
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = main_scene.instantiate()
	get_root().add_child(main)
	await process_frame
	await process_frame
	clock = get_root().get_node_or_null("Clock")
	check(clock != null, "Clock autoload should exist")
	check(main.get("performance") == null, "fresh main should have no performance")
	main.call("_end_play")
	check(main.get("performance") == null, "_end_play on empty must not crash")

	# --- 直接跑 ChartPerformance ---
	var ChartPerformance := load("res://scripts/game/chart_performance.gd")
	var perf: Node = ChartPerformance.new()
	main.add_child(perf)
	var cam: Node = main.get("rig")
	var stage: Node = main.get("stage")
	var started: bool = perf.start(cam, stage, SongLibrary.load_chart(id), SongLibrary.audio_path(id))
	check(started, "ChartPerformance.start() returned false")
	check(clock.mode == "song", "Clock should be in song mode, got %s" % clock.mode)
	check(clock._bed.stream != null, "Clock bed stream should be non-null (decode failed?)")

	# 时间对准：让 play 模式自己的 t 落在第一拍（0.5s）的判定窗里，再键 + 鼠标各打一下
	var note_t: float = float(perf.get("lanes_sec")[0][0]["t"])
	perf.set("t", note_t + 0.02)
	perf.call("_press", "test", 0)
	var hud: Control = perf.get("hud")
	check(bool(hud.get("imported_chart")), "imported songs should use the shared score HUD in chart mode")
	var row1: Rect2 = hud.call("row_rect", 1)
	check(row1.has_area(), "the score HUD should lay out imported tracks on startup")
	perf.set("t", note_t + 0.02)
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = row1.get_center()
	perf.play_input(mb)
	var hits_before: int = int(perf.get("hits"))
	check(hits_before >= 2, "mouse + key hits expected >= 2, got %d" % hits_before)
	# 命中后该轨的「补声层」应该被触发（缺口被补回来）
	await process_frame
	var restored := 0
	for pool in perf.get("_lanes_gain"):
		for q: AudioStreamPlayer in pool:
			if q.playing:
				restored += 1
	var quality_ok := false
	for e in perf.get("lanes_sec")[0]:
		if e["judged"] and e["hit"] and e["quality"] in ["perfect", "good"]:
			quality_ok = true
	check(quality_ok, "a hit should be graded perfect/good")
	print("restored voices playing=", restored, " (0 in headless without stems; sample path used)")
	# 松开后还能再按：之前按住状态残留会导致后续按键全部无效
	perf.call("_release", "test")
	check(not (perf.get("_held_by_source") as Dictionary).has("test"), "release must clear the held state")
	var e2: Dictionary = perf.get("lanes_sec")[0][1]
	check(not e2["judged"], "second note should still be unjudged before we hit it")
	perf.set("t", float(e2["t"]) + 0.01)
	perf.call("_press", "again", 0)
	check(bool(e2["hit"]), "pressing again after a release must still register a hit")
	# 空格也算打拍（以前被丢掉）
	var e3: Dictionary = perf.get("lanes_sec")[0][2] if (perf.get("lanes_sec")[0] as Array).size() > 2 else {}
	if not e3.is_empty():
		perf.set("t", float(e3["t"]) + 0.01)
		var sp := InputEventKey.new()
		sp.keycode = KEY_SPACE
		sp.pressed = true
		perf.play_input(sp)
		check(bool(e3["hit"]) or e3["judged"], "space should strike the nearest note")

	# Esc / close
	perf.close()
	await process_frame
	check(clock.mode != "song", "Clock should leave song mode after close, got %s" % clock.mode)

	# --- 缺谱面时 start 返回 false ---
	var bad: Node = ChartPerformance.new()
	main.add_child(bad)
	var ok_bad: bool = bad.start(cam, stage, {}, "user://does_not_exist.wav")
	check(not ok_bad, "start() should return false for a missing audio file")
	bad.queue_free()

	# --- 主程序 _play_imported 全流程 ---
	main.call("_play_imported", id)
	await process_frame
	check(main.get("performance") != null, "_play_imported should create a performance")
	check(main.get("imported_id") == id, "imported_id should be set")
	main.call("_end_play")
	main.call("_leave_imported")
	await process_frame
	check(main.get("performance") == null, "leaving imported play should clear performance")
	check(main.get("imported_id") == "", "leaving imported play should clear imported_id")

	main.call("_play_imported", id)
	await process_frame
	var completed: Node = main.get("performance")
	check(completed != null, "the same imported song should reopen after leaving")
	if completed != null:
		completed.call("_finish")
		check(main.get("performance") == null, "imported completion should clear performance")
		check(main.get("stage").look == main.get("stage").results_look, "imported results should restore the results look")
		check((main.get("actions_layer") as CanvasLayer).visible, "imported results should restore the title actions")
		check(not main.get("rig").live, "imported results should stop live camera tracking")

	print("failures: ", failures)
	_cleanup_test_songs()
	SongLibrary.delete(id)
	DirAccess.remove_absolute(src)
	main.queue_free()
	await process_frame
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
