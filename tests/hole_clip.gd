extends SceneTree
## 游玩补声只能补「这一小段」：
##   1. 每个音符都切出了 clip，长度 ≈ 音符长度（tap 约 0.3 秒），绝不是整首歌
##   2. 挖空后的 bed 在标签窗口里是静音，窗口外有声音
##   3. 命中时播放器拿到的是 clip、并且播完会停
##
## 需要 song 的 stems 目录里有 .wav（挖掘用）；没有就跳过并说明。

var fails: Array[String] = []


func _check(ok: bool, msg: String) -> void:
	if not ok:
		fails.append(msg)
		print("  ✗ ", msg)


func _init() -> void:
	for n in ["G", "GameSession"]:
		if root.get_node_or_null(n) == null:
			var x: Node = load("res://scripts/core/g.gd").new() if n == "G" else load("res://scripts/game/game_session.gd").new()
			x.name = n
			root.add_child(x)
		await process_frame
	if root.get_node_or_null("Clock") == null:
		var c: Node = load("res://scripts/core/clock.gd").new()
		c.name = "Clock"
		root.add_child(c)
		await process_frame

	var Lib := load("res://scripts/song/song_library.gd")
	var ids: Array = Lib.list()
	var id := ""
	for s in ids:
		if Lib.stem_wav_path(str(s["id"]), "drums") != "":
			id = str(s["id"])
			break
	if id == "":
		print("跳过：没有带 .wav 分轨的歌曲")
		quit(0)
		return
	print("用歌曲：", id)

	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	scene.call("_play_imported", id)
	await create_timer(0.2).timeout
	var perf: Node = scene.get("performance")
	_check(perf != null, "play mode failed to start")
	if perf == null:
		quit(1)
		return
	var lanes_sec: Array = perf.get("lanes_sec")
	var beds: Dictionary = perf.get("_beds")
	_check(beds.size() == 3, "all three stems should be cut into beds, got %d" % beds.size())

	# 1) clip 长度 = 音符长度 + 挖空余量（约 0.29s for tap），绝不接近整首
	var checked := 0
	for lane in 3:
		var arr: Array = lanes_sec[lane]
		if arr.is_empty():
			continue
		for e in arr:
			var clip: AudioStreamWAV = e.get("clip", null)
			_check(clip != null, "lane %d note @%.2f has no clip" % [lane, float(e["t"])])
			if clip == null:
				continue
			var expect := float(e["dur"]) + 0.06
			_check(absf(clip.get_length() - expect) < 0.12,
				"clip length %.2f should match the note (%.2f)" % [clip.get_length(), expect])
			checked += 1
			if checked >= 30:
				break
		if checked >= 30:
			break
	_check(checked > 0, "no clips were produced")
	print("checked %d clips" % checked)

	# 2) 挖空处静音、其它地方有声
	for lane in beds:
		var w: AudioStreamWAV = beds[lane]
		var d := w.data
		var rate := w.mix_rate
		var pk_in := 0
		for e in (lanes_sec[lane] as Array).slice(0, 40):
			var a := int(float(e["t"]) * rate)
			var b := int((float(e["t"]) + float(e["dur"])) * rate)
			for k in range(a, b, 16):
				pk_in = maxi(pk_in, absi(d.decode_s16(k * 4)))
		var pk_out := 0
		for k in range(0, d.size() / 4, 997):
			pk_out = maxi(pk_out, absi(d.decode_s16(k * 4)))
		_check(pk_in == 0, "lane %d bed should be silent inside holes (peak %d)" % [lane, pk_in])
		_check(pk_out > 1000, "lane %d bed should be audible outside holes (peak %d)" % [lane, pk_out])

	# 3) 命中播放的是 clip（落在该轨补声池里的某个播放器上，而非整条分轨）
	#    注：无音频驱动的 headless 里 playing 不会自然结束，所以这里只校验「打到的是 clip」
	var hits_lane := -1
	for lane in 3:
		if not (lanes_sec[lane] as Array).is_empty():
			hits_lane = lane
			break
	var ev: Dictionary = lanes_sec[hits_lane][0]
	perf.set("t", float(ev["t"]) + 0.01)
	perf.call("_press", "test", hits_lane)
	var pool: Array = (perf.get("_lanes_gain") as Array)[hits_lane]
	var gain: AudioStreamPlayer = null
	for q: AudioStreamPlayer in pool:
		if q.stream == ev.get("clip"):
			gain = q
			break
	_check(gain != null, "hit should land on a pooled player with the note clip")
	var qlen := gain.stream.get_length() if gain != null and gain.stream else 0.0
	print("playing clip of %.2f s" % qlen)

	print("failures: ", fails)
	scene.call("_end_play")
	quit(0 if fails.is_empty() else 1)
