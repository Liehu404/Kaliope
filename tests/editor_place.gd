extends SceneTree
## 标谱器打点对齐：标记点必须正好落在点击时蓝线所在的位置。
##
##   暂停/播放中点击空白 → 音符时间 == 该 x 在同一时刻映射出的时间（误差 < 1.5ms / < 20ms）
##   打开 1/8 吸附 → 落点在被点位置的半格以内，并落在网格上
##
## 与 editor_smoke.gd 一样手动挂 autoload，因为无头测试没有它们。

var ed; var board; var fails := []
func _chk(ok, msg):
	if not ok: fails.append(msg); print("  ✗ ", msg)
func _last():
	var arr = ed.lanes[1]
	for n in arr:
		if n["id"] == ed.get("_next_id") - 1: return n
	return arr[arr.size()-1]
func _click(x, y):
	var e := InputEventMouseButton.new(); e.button_index = MOUSE_BUTTON_LEFT; e.pressed = true; e.position = Vector2(x, y); board.gui_input.emit(e)
	var u := InputEventMouseButton.new(); u.button_index = MOUSE_BUTTON_LEFT; u.pressed = false; u.position = Vector2(x, y); board.gui_input.emit(u)
func _initialize():
	if root.get_node_or_null("G") == null:
		var g_node: Node = load("res://scripts/core/g.gd").new()
		g_node.name = "G"
		root.add_child(g_node)
		await process_frame
	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await create_timer(1.0).timeout
	scene.call("_open_editor", "后来_-_刘若英")
	await create_timer(1.5).timeout
	ed = scene.call("_find_editor"); board = ed.get("_board")
	var y = 262.0
	print("snap=", ed.get("snap_label"), " span=", snappedf(ed.get("span"),0.01))
	# 暂停
	for x in [260.0, 900.0, 1800.0, 2400.0, 1400.0]:
		var exp = ed.call("_time_at", x, board.size.x)
		_click(x, y)
		var n = _last()
		_chk(absf(float(n["t"]) - exp) < 0.0015, "paused x=%d exp=%.3f got=%.3f" % [x, exp, n["t"]])
	# 播放：在播放头右侧那段视窗里点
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
	# 吸附 1/8 @120
	ed.call("_set_bpm", "120")
	ed.set("snap_label", "1/8")
	var exp2 = ed.call("_time_at", 1400.0, board.size.x)
	_click(1400.0, y)
	var n2 = _last()
	print("1/8: click t=%.3f placed=%.3f" % [exp2, n2["t"]])
	_chk(absf(float(n2["t"]) - exp2) <= 0.125 + 0.002, "1/8 snap within half grid")
	print("failures: ", fails)
	quit(0 if fails.is_empty() else 1)
