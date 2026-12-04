extends SceneTree
## 端到端：合成 120 BPM 的 wav → 导入 → 自动分析 → 读回 → 删除。

func _init() -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.stereo = false
	var n := 22050 * 10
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
	var src := "user://auto_test.wav"
	wav.save_to_wav(src)

	var r := SongImport.import_file(src, "自动导入测试", "test")
	print("ok=", r.get("ok"), " err=", r.get("error", ""))
	if r.get("ok", false):
		var id: String = r["id"]
		var c := SongLibrary.load_chart(id)
		var lanes: Array = c["lanes"]
		print("id=", id, " bpm=", roundf(float(c["bpm"])), " len=", roundf(float(c["length"])),
			" lanes=", [lanes[0].size(), lanes[1].size(), lanes[2].size()])
		print("audio=", SongLibrary.audio_path(id))
		SongLibrary.delete(id)
		print("remaining=", SongLibrary.list().size())
	DirAccess.remove_absolute(src)
	quit()
