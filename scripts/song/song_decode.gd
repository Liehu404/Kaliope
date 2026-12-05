class_name SongDecode
extends Node
## 在场景树里把压缩音频解成 PCM（AudioStreamOggVorbis / MP3 的 mix_audio 需要引擎在跑）。
## 无头测试里也成立：自己是 Node，挂在树上就会参与帧循环。

var rate := 44100


func decode(path: String) -> Dictionary:
	var stream := SongImport.load_audio(path)
	if not (stream is AudioStream):
		return {}
	rate = 44100 if not ("mix_rate" in stream) else maxi(1, int(stream.get("mix_rate")))
	var total := int(stream.get_length() * rate)
	if total <= 0:
		return {}
	var pb := stream.instantiate_playback()
	if pb == null:
		return {}
	if DisplayServer.get_name() == "headless" or _no_backend():
		return _mix_all(pb, total)
	if not is_inside_tree():
		# 无头脚本里没人 add_child 时，直接同步混（可能拿到少量帧）
		return _mix_all(pb, total)
	var out := PackedVector2Array()
	out.resize(total)
	var got := 0
	var idle := 0
	while got < total:
		var part: PackedVector2Array = pb.mix_audio(16384, 2)
		if part.is_empty():
			idle += 1
			if idle > 60:       # 约 1 秒还不出声就放弃（正常情况一两帧就有）
				break
			await get_tree().process_frame
			continue
		idle = 0
		for v in part:
			if got >= total:
				break
			out[got] = v
			got += 1
		await get_tree().process_frame
	return _to_dict(out, got)


## 无头 / Dummy 音频驱动不会真正混音，mix_audio 永远拿不到帧
func _no_backend() -> bool:
	if not AudioServer.has_method("get_driver_name"):
		return false
	return str(AudioServer.call("get_driver_name")).to_lower() == "dummy"


func _mix_all(pb: AudioStreamPlayback, total: int) -> Dictionary:
	var out := PackedVector2Array()
	out.resize(total)
	var got := 0
	var idle := 0
	while got < total:
		var part: PackedVector2Array = pb.mix_audio(16384, 2)
		if part.is_empty():
			idle += 1
			if idle > 8:
				break
			# 给解码线程一点时间
			var t0 := Time.get_ticks_usec()
			while Time.get_ticks_usec() - t0 < 300:
				pass
			# 无头 / Dummy 音频驱动不会真正混音，多试几次就放弃
			if _no_backend() and idle > 3:
				break
			continue
		idle = 0
		for v in part:
			if got >= total:
				break
			out[got] = v
			got += 1
	return _to_dict(out, got)


func _to_dict(out: PackedVector2Array, got: int) -> Dictionary:
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(got)
	right.resize(got)
	for i in got:
		left[i] = out[i].x
		right[i] = out[i].y
	return {"rate": rate, "left": left, "right": right}
