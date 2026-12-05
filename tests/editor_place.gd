extends SceneTree
## 标谱器打点对齐：标记点必须正好落在点击时蓝线所在的位置。
##
##   暂停/播放中点击空白 → 音符时间 == 该 x 在同一时刻映射出的时间（误差 < 1.5ms / < 20ms）
##   打开 1/8 吸附 → 落点在被点位置的半格以内，并落在网格上
##
## 与 editor_smoke.gd 一样手动挂 autoload，因为无头测试没有它们。

var ed; var board; var fails := []
var press_x := 0.0      # 最近一次按下时鼠标下的时间（蓝线所在处）
func _chk(ok, msg):
	if not ok: fails.append(msg); print("  ✗ ", msg)
## 最近创建的音符（按 id 找，排序后也能对上）
func _last() -> Dictionary:
	var best := {}
	var best_id := -1
	for l in 3:
		for n in ed.lanes[l]:
			var id := int(n.get("id", -1))
			if id > best_id:
				best_id = id
				best = n
	return best
func _click(x, y):
	press_x = ed.call("_time_at", x, board.size.x)
	# 左键单击空白不再新建，用右键新建
	var e := InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_RIGHT; e.pressed = true; e.position = Vector2(x, y); board.gui_input.emit(e)
func _initialize():
	if root.get_node_or_null("G") == null:
		var g_node: Node = load("res://scripts/core/g.gd").new()
		g_node.name = "G"
		root.add_child(g_node)
		await process_frame
	for n in ["Clock", "GameSession"]:
		if root.get_node_or_null(n) == null:
			var x: Node = load("res://scripts/core/clock.gd").new() if n == "Clock" else load("res://scripts/game/game_session.gd").new()
			x.name = n
			root.add_child(x)
			await process_frame
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var library := load("res://scripts/song/song_library.gd")
	var id: String = library.make_id("标谱落点测试")
	library.save_chart(id, {"length": 12.0, "bpm": 120.0, "lanes": [[], [], []]})
	var audio := AudioStreamWAV.new()
	audio.mix_rate = 22050
	var samples := PackedByteArray()
	samples.resize(audio.mix_rate * 12 * 2)
	audio.data = samples
	audio.save_to_wav(library.path_of(id) + "/audio.wav")
	scene.call("_open_editor", id)
	await process_frame
	await process_frame
	ed = scene.call("_find_editor")
	if ed == null:
		print("failures: editor did not open")
		library.delete(id)
		quit(1)
		return
	board = ed.get("_board")
	ed.call("_set_bpm", "120")
	var y: float = ed.call("_sub_mid", 1, 0)
	print("snap=", ed.get("snap_label"), " span=", snappedf(ed.get("span"),0.01))
	ed.call("seek", 1.5)
	# 暂停：右键新建，落点 == 点击处蓝线的时间
	for fraction in [0.15, 0.35, 0.65, 0.9]:
		var x := lerpf(float(ed.HEAD_W), board.size.x, fraction)
		var exp = ed.call("_time_at", x, board.size.x)
		_click(x, y)
		var n = _last()
		_chk(absf(float(n["t"]) - exp) < 0.002, "paused x=%d exp=%.3f got=%.3f" % [x, exp, n["t"]])
	# 播放时换到空乐器轨，避免右键删掉暂停阶段加的音符。
	y = ed.call("_sub_mid", 0, 0)
	ed.call("play")
	for i in 5:
		await create_timer(0.4).timeout
		var now = ed.call("current_time")
		var x = float(ed.call("_x_of", now, board.size.x)) + 150.0 + i * 80.0
		if x > board.size.x - 40.0: x = board.size.x - 40.0
		var exp = ed.call("_time_at", x, board.size.x)
		_click(x, y)
		var n = _last()
		_chk(absf(float(n["t"]) - exp) < 0.02, "playing x=%d exp=%.3f got=%.3f" % [x, exp, n["t"]])
	ed.call("pause")
	# 吸附 1/8：落点在被点位置半格以内
	y = ed.call("_sub_mid", 2, 0)
	ed.set("snap_label", "1/8")
	var exp2 = ed.call("_time_at", 1000.0, board.size.x)
	_click(1000.0, y)
	var n2 = _last()
	print("1/8: click t=%.3f placed=%.3f" % [exp2, n2["t"]])
	_chk(absf(float(n2["t"]) - exp2) <= 0.125 + 0.002, "1/8 snap within half grid")
	_chk(is_equal_approx(float(n2["t"]), snappedf(float(n2["t"]), 0.25)), "1/8 snap should land on the grid")
	ed.call("_back")
	scene.queue_free()
	await process_frame
	library.delete(id)
	print("failures: ", fails)
	quit(0 if fails.is_empty() else 1)
