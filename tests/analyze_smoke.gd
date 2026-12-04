extends SceneTree
## 无头验证：生成一段带节拍的 wav → 自动分析 → 检查 BPM 与三条轨的音符数。

func _init() -> void:
	# 120 BPM：每 0.5 秒一次低频"鼓" + 每 0.25 秒一记高频"镲"
	var sr := 22050
	var seconds := 12
	var n := sr * seconds
	var data := PackedFloat32Array()
	data.resize(n)
	for i in n:
		var t := float(i) / sr
		var v := 0.0
		# 低频鼓点：每 0.5 秒
		var ph := fmod(t, 0.5)
		if ph < 0.08:
			v += sin(TAU * 70.0 * t) * exp(-ph * 40.0) * 0.9
		# 高频镲：每 0.25 秒，错开鼓点
		var ph2 := fmod(t + 0.125, 0.25)
		if ph2 < 0.03:
			v += (randf() * 2.0 - 1.0) * exp(-ph2 * 120.0) * 0.35
		data[i] = v

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32767.0))
	wav.data = bytes
	var path := "user://_analyze_test.wav"
	wav.save_to_wav(path)

	var result := SongAnalyze.build(path)
	var chart: Dictionary = result.get("chart", {})
	var lanes: Array = chart.get("lanes", [[], [], []])
	print("bpm=", roundf(float(chart.get("bpm", 0.0))), " length=", roundf(float(chart.get("length", 0.0))),
		" lanes=", [lanes[0].size(), lanes[1].size(), lanes[2].size()])
	if lanes[0].size() > 2:
		print("first drum times:", [lanes[0][0]["t"], lanes[0][1]["t"], lanes[0][2]["t"]])
	DirAccess.remove_absolute(path)
	quit()
