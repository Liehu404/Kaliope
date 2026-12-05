extends SceneTree
## 导入 → 游玩导入的歌：覆盖之前崩掉的那条路径。
##
##   1. performance 为空时调用 _end_play() 不再抛错（主程序的 SCRIPT ERROR 根因）
##   2. ChartPerformance.start() 能在 headless 下拿到非空音频流并返回 true
##   3. 真正的动作键、早晚窗、旧谱动作值及宽松输入都能正确判定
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
	var src := "user://play_test_%d.wav" % Time.get_ticks_usec()
	wav.save_to_wav(src)

	var r := SongImport.import_file(src, "游玩测试", "")
	check(bool(r.get("ok", false)), "import failed: %s" % r.get("error", ""))
	var id: String = str(r.get("id", ""))
	print("imported id=", id, " audio=", SongLibrary.audio_path(id))

	var chart := SongLibrary.load_chart(id)
	chart["lanes"] = [
		[{"t": 0.5, "dur": 0.25, "type": "tap", "sub": 2}, {"t": 2.5, "dur": 0.25, "type": "tap"}],
		[{"t": 3.0, "dur": 0.25, "type": "tap", "sub": 1}],
		[{"t": 4.0, "dur": 0.25, "type": "tap", "sub": 2}],
	]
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
	var started: bool = await perf.start(cam, stage, SongLibrary.load_chart(id), SongLibrary.audio_path(id))
	check(started, "ChartPerformance.start() returned false")
	check(clock.mode == "song", "Clock should be in song mode, got %s" % clock.mode)
	check(clock._bed.stream != null, "Clock bed stream should be non-null (decode failed?)")

	# 时间对准：让 play 模式自己的 t 落在第一拍（0.5s）的判定窗里。
	# 新语义：动作键要「动作对 + 时机对」才算 perfect；宽松输入（空格/鼠标/D-F-J）只算 good。
	var notes0: Array = perf.get("lanes_sec")[0]
	var e0: Dictionary = notes0[0]
	var act0 := int(e0.get("sub", 0))
	clock._seek(float(e0["t"]) + 0.02)
	# 按对该音符的动作键 → 命中
	var kc: int = PlayKeys.action_key(0, act0)
	var kd := InputEventKey.new()
	kd.keycode = kc
	kd.pressed = true
	perf.play_input(kd)
	check(bool(e0["hit"]), "pressing the matching action key should hit the note")
	check(e0["quality"] == "perfect", "an on-time exact action should grade PERFECT")
	perf.call("_flush_fx")
	check(perf.hud.combo == 1 and stage._note_lights[3].y > 0.0, "a chart hit should drive both HUD and drum lighting")
	perf.call("_release", "key%d" % kc)
	var hud: Control = perf.get("hud")
	check(bool(hud.get("imported_chart")), "imported songs should use the shared score HUD in chart mode")
	var row1: Rect2 = hud.call("row_rect", 1)
	check(row1.has_area(), "the score HUD should lay out imported tracks on startup")
	# 命中后该轨的「补声层」应该被触发（缺口被补回来）
	await process_frame
	var restored := 0
	for pool in perf.get("_lanes_gain"):
		for q: AudioStreamPlayer in pool:
			if q.playing:
				restored += 1
	print("restored voices playing=", restored, " (0 in headless without stems; sample path used)")
	# 动作按错：时间对但动作不对 → 不算命中（WRONG）
	var e2: Dictionary = notes0[1]
	check(not e2["judged"], "second note should still be unjudged before we hit it")
	var wrong_act := (int(e2.get("sub", 0)) + 1) % maxi(1, PlayKeys.LANE_ACTIONS[0])
	perf.set("t", float(e2["t"]) + 0.01)
	perf.call("_press", "wrongkey", 0, wrong_act)
	check(not bool(e2["hit"]), "wrong action key must not hit the note")
	# 按对动作 → 命中
	perf.set("t", float(e2["t"]) + 0.01)
	perf.call("_press", "rightkey", 0, int(e2.get("sub", 0)))
	check(bool(e2["hit"]), "correct action key after a wrong one should still hit")
	var guitar: Dictionary = perf.lanes_sec[1][0]
	perf.t = float(guitar["t"]) - 0.19
	perf.call("_press", "early", 1, 1)
	check(not guitar["hit"], "an action before the early window must miss")
	perf.t = float(guitar["t"]) + 0.21
	perf.call("_press", "late", 1, 1)
	check(not guitar["hit"], "an action beyond the late window must miss")
	clock._seek(float(guitar["t"]) + 0.01)
	var sp := InputEventKey.new()
	sp.keycode = KEY_SPACE
	sp.pressed = true
	perf.play_input(sp)
	check(guitar["hit"] and guitar["quality"] == "good", "space should land a GOOD on the nearest note")
	var sample_pool: Array = perf.get("_samples")
	check(sample_pool.any(func(voice): return voice.stream == preload("res://audio/live/bass_note_36.ogg")),
		"an unseparated guitar action should play the corresponding bass sample")
	var piano: Dictionary = perf.lanes_sec[2][0]
	check(piano["sub"] == 1, "older third piano action must normalize to playable key 8")
	clock._seek(float(piano["t"]) + 0.01)
	var eight := InputEventKey.new()
	eight.keycode = KEY_8
	eight.pressed = true
	perf.play_input(eight)
	check(piano["hit"], "the normalized piano note must respond to key 8")

	var mixed := clock._bed.stream as AudioStreamWAV
	check(mixed != null and mixed.get_length() >= 5.9, "without stems keep the mixed backing duration")
	if mixed != null:
		var sample_index := int(0.52 * mixed.mix_rate) * 4
		check(mixed.data.decode_s16(sample_index) == 0, "mixed backing needs a hole at the marked note")
		# 漏拍惩罚是「有限时长」：0.5 的音符静音到 ~0.5+dur+MID_SILENCE≈1.35s 就恢复，
		# 不会因为下一个音符在 2.5s 而把整段空档挖掉（那样长空档会无故静音）。
		var any_after_punish := false
		for k in range(int(1.5 * mixed.mix_rate), mini(mixed.data.size() / 4, int(2.4 * mixed.mix_rate)), 13):
			if absi(mixed.data.decode_s16(k * 4)) > 0:
				any_after_punish = true
				break
		check(any_after_punish, "backing must resume after the miss punishment, not stay silent across the gap")

	# Esc / close
	perf.close()
	await process_frame
	check(clock.mode != "song", "Clock should leave song mode after close, got %s" % clock.mode)

	# --- 缺谱面时 start 返回 false ---
	var bad: Node = ChartPerformance.new()
	main.add_child(bad)
	var ok_bad: bool = await bad.start(cam, stage, {}, "user://does_not_exist.wav")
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
