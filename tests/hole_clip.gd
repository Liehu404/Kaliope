extends SceneTree
## 游玩补声只能补「这一小段」：
##   1. 每个音符都切出了 clip，长度 ≈ 音符长度（tap 约 0.3 秒），绝不是整首歌
##   2. 挖空后的 bed 在标签窗口里是静音，窗口外有声音
##   3. 命中时播放器拿到的是 clip、并且播完会停
##
## 创建独立的分轨夹具，覆盖相邻缺口、分离人声和长按的提前释放。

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
	var id: String = Lib.make_id("分轨补声回归")
	var path: String = Lib.path_of(id)
	var wav := _make_wav()
	Lib.write_json(path + "/meta.json", {"title": id, "length": 3.0})
	Lib.write_json(path + "/stems/info.json", {})
	for part in ["drums", "bass", "other", "vocals"]:
		wav.save_to_wav(path + "/stems/" + part + ".wav")
	wav.save_to_wav(path + "/audio.wav")
	Lib.save_chart(id, {"bpm": 120.0, "length": 3.0, "lanes": [
		[{"t": 0.5, "dur": 0.6, "type": "hold", "sub": 1}, {"t": 0.7, "dur": 0.25, "type": "tap", "sub": 2}],
		[{"t": 1.2, "dur": 0.25, "type": "tap"}],
		[{"t": 1.6, "dur": 0.25, "type": "tap"}],
	]})

	var scene: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	scene.call("_play_imported", id)
	await create_timer(0.2).timeout
	var perf: Node = scene.get("performance")
	_check(perf != null, "play mode failed to start")
	if perf == null:
		Lib.delete(id)
		quit(1)
		return
	var lanes_sec: Array = perf.get("lanes_sec")
	var beds: Dictionary = perf.get("_beds")
	_check(beds.size() == 3, "all three stems should be cut into beds, got %d" % beds.size())

	# 1) clip 长度 = 音符 + 漏拍惩罚静音（MISS_SILENCE），但被「下一个音符」封顶；绝不接近整首
	var miss := 0.6   # 与 chart_performance.gd 的 MISS_SILENCE 保持一致
	var checked := 0
	for lane in 3:
		var arr: Array = lanes_sec[lane]
		if arr.is_empty():
			continue
		for i in arr.size():
			var e: Dictionary = arr[i]
			var clip: AudioStreamWAV = e.get("clip", null)
			_check(clip != null, "lane %d note @%.2f has no clip" % [lane, float(e["t"])])
			if clip == null:
				continue
			# 期望长度：音符 + 惩罚，但不能超过到下一个音符的距离
			var want := float(e["dur"]) + 0.06 + miss
			if i + 1 < arr.size():
				var gap := float(arr[i + 1]["t"]) - float(e["t"]) - 0.02
				want = minf(want, gap)
			# 上限不超过整首的 1/4，确保不是误挖整轨
			_check(clip.get_length() < float(perf.get("_finish_t")) * 0.25,
				"clip too long (%.2f) — should not span whole track" % clip.get_length())
			_check(clip.get_length() <= want + 0.14,
				"clip length %.2f should be ≤ note+punishment (%.2f)" % [clip.get_length(), want])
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

	# 鼓轨两段重叠的区间都需要从原始 PCM 切出音头。
	var overlap: AudioStreamWAV = lanes_sec[0][1].get("clip")
	if overlap != null:
		_check(absi(overlap.data.decode_s16(int(0.04 * overlap.mix_rate) * 4)) > 1000,
			"overlapping notes must retain their original sound")
	var voice: AudioStreamPlayer = perf.get("_voice")
	_check(voice != null and voice.bus == "Voice" and voice.playing, "vocals should play on the independent bus")

	var ev: Dictionary = lanes_sec[0][0]
	perf.set("t", float(ev["t"]) + 0.01)
	perf.call("_press", "test", 0, 1)
	var gain: AudioStreamPlayer = null
	for player: AudioStreamPlayer in perf.get("_lanes_gain")[0]:
		if player.stream == ev.get("clip"):
			gain = player
			break
	_check(gain != null and gain.playing, "the hit should immediately start its pooled clip")
	perf.call("_release", "test")
	_check(gain != null and not gain.playing, "early release should stop only the held voice")

	print("failures: ", fails)
	scene.call("_end_play")
	scene.queue_free()
	await process_frame
	Lib.delete(id)
	quit(0 if fails.is_empty() else 1)


func _make_wav() -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.mix_rate = 22050
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	var data := PackedByteArray()
	data.resize(3 * wav.mix_rate * 2)
	for frame in 3 * wav.mix_rate:
		data.encode_s16(frame * 2, 11000)
	wav.data = data
	return wav
