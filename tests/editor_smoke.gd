extends SceneTree
## 无头验证标谱器能构建界面、能加/删/清空音符并写回 chart.json。

func _init() -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 22050
	wav.stereo = false
	var n := 22050 * 6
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
	var src := "user://editor_test.wav"
	wav.save_to_wav(src)

	var r := SongImport.import_file(src, "编辑器测试", "")
	print("import ok=", r.get("ok"))
	var id: String = str(r.get("id", ""))

	var root := Node.new()
	get_root().add_child(root)
	var ed = load("res://scripts/editor/song_editor.gd").new()
	root.add_child(ed)
	ed.setup(id)
	await process_frame
	await process_frame

	var before: int = ed.lanes[0].size()
	ed.add_note(0, 1.25)
	ed.add_note(1, 2.0)
	ed.add_note(2, 3.5)
	print("notes after add:", [ed.lanes[0].size(), ed.lanes[1].size(), ed.lanes[2].size()])
	ed.seek(1.25)
	ed._snap()
	ed._save()

	var reloaded := SongLibrary.load_chart(id)
	print("saved lanes:", [reloaded["lanes"][0].size(), reloaded["lanes"][1].size(), reloaded["lanes"][2].size()])
	print("bpm:", roundf(float(reloaded["bpm"])))

	# 清空当前轨
	ed.lane = 0
	ed._clear_lane()
	print("after clear lane0:", [ed.lanes[0].size(), ed.lanes[1].size(), ed.lanes[2].size()])

	ed.queue_free()
	root.queue_free()
	SongLibrary.delete(ProjectSettings.globalize_path(src).get_base_dir() + "/x")
	DirAccess.remove_absolute(src)
	quit()
