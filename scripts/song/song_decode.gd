class_name SongDecode
extends Node
## 在场景树里把压缩音频解成 PCM（AudioStreamOggVorbis / MP3 的 mix_audio 需要引擎在跑）。
## 无头测试里也成立：自己是 Node，挂在树上就会参与帧循环。

var rate := 44100


func decode(path: String) -> Dictionary:
	var stream := SongImport.load_audio(path)
	if stream == null:
		return {}
	rate = int(AudioServer.get_mix_rate())
	var total := int(stream.get_length() * rate)
	if total <= 0:
		return {}
	var playback := stream.instantiate_playback()
	if playback == null:
		return {}
	playback.start()
	var out := PackedVector2Array()
	out.resize(total)
	var got := 0
	var yield_frames := is_inside_tree() and DisplayServer.get_name() != "headless"
	while got < total:
		var block := playback.mix_audio(1.0, mini(16384, total - got))
		if block.is_empty():
			break
		for frame: Vector2 in block:
			out[got] = frame
			got += 1
		if yield_frames and got < total:
			await get_tree().process_frame
	playback.stop()
	return _to_dict(out, got) if got > 0 else {}


func _to_dict(out: PackedVector2Array, got: int) -> Dictionary:
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(got)
	right.resize(got)
	for i in got:
		left[i] = out[i].x
		right[i] = out[i].y
	return {"rate": rate, "left": left, "right": right}
