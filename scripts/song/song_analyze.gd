class_name SongAnalyze
extends RefCounted
## 从一段音频里估出"能玩"的建议谱面。
##
## 在 GDScript 里做 Demucs 级别的分轨不现实，所以这里只做三件足够的事：
##   1. 把 PCM 按 20 ms 切帧，算全频带能量 → 起音包络
##   2. 用包络的自相关估 BPM（60–180 之间取最强周期）
##   3. 用帧能量相对周围的中位数判断"这一帧是不是重音"（相对重音，不是绝对响度），
##      重音按频带粗分成三档：低频→鼓、中频→吉他、高频→钢琴
##
## 结果是一份和手标谱面结构完全一致的 chart，导入后可以进编辑器逐点修正。

const HOP := 0.02          # 20 ms 一帧
const MIN_BPM := 60.0
const MAX_BPM := 180.0


static func build(path: String) -> Dictionary:
	var pcm := read_pcm(path)
	if pcm.is_empty():
		# ogg / mp3：拿不到 PCM，只给出时长和默认 BPM，谱面留给编辑器标
		var chart := SongLibrary.empty_chart(120.0)
		chart["length"] = SongImport.load_audio(path).get_length() \
			if SongImport.load_audio(path) is AudioStream else 0.0
		chart["auto"] = false
		return {"ok": false, "chart": chart}

	var sr: int = pcm["rate"]
	var left: PackedFloat32Array = pcm["left"]
	var length := float(left.size()) / float(sr)

	var frames := _frames(left, sr)
	var bpm := _estimate_bpm(frames.hop_energy, HOP)
	var chart := SongLibrary.empty_chart(bpm)
	chart["length"] = length

	# 分频带能量
	var low := _band(left, sr, 40.0, 250.0)       # 底鼓 / 低频
	var mid := _band(left, sr, 250.0, 2000.0)     # 吉他 / 人声
	var high := _band(left, sr, 2000.0, 8000.0)   # 钢琴 / 镲片

	var lanes: Array = [[], [], []]
	lanes[0] = _pick(low, HOP, 0.18, 0.12)
	lanes[1] = _pick(mid, HOP, 0.30, 0.18)
	lanes[2] = _pick(high, HOP, 0.34, 0.18)
	chart["lanes"] = lanes
	chart["auto"] = true
	return {"ok": true, "chart": chart, "frames": frames.energy.size()}


# ---------------------------------------------------------------- PCM

static func read_pcm(path: String) -> Dictionary:
	## 统一读成 {rate, left, right}。wav 直接展开；ogg/mp3 交给 Godot 解码。
	var ext := path.get_extension().to_lower()
	if ext != "wav":
		return {}      # 见 load_pcm_stream：压缩格式没有可读 PCM
	return _read_wav(path)


static var _pcm_cache := {}


## 从单声道 PCM 估 BPM：找最强的周期性（60–200 BPM），返回结果已被折到 60–180。
static func estimate_bpm(pcm: Dictionary, analyze_all: bool = false) -> float:
	if pcm.is_empty():
		return 0.0
	var mono: PackedFloat32Array = pcm.get("mono", pcm["left"])
	var rate: int = pcm["rate"]
	var hop := maxi(1, int(rate * 0.01))
	var n := mono.size() / hop if analyze_all else mini(mono.size() / hop, 1200)
	if n < 100:
		return 0.0
	var rms := PackedFloat32Array()
	rms.resize(n)
	for f in n:
		var acc := 0.0
		var a := f * hop
		for i in range(a, mini(a + hop, mono.size()), 4):
			acc += mono[i] * mono[i]
		rms[f] = sqrt(acc / float(maxi(1, hop / 4)))
	var onset := PackedFloat32Array()
	onset.resize(n)
	for f in range(1, n):
		onset[f] = maxf(0.0, rms[f] - rms[f - 1])
	var best_lag := 0
	var best := -1.0
	for lag in range(30, mini(101, n / 2)):
		var acc := 0.0
		for f in range(n - lag):
			acc += onset[f] * onset[f + lag]
		if acc > best:
			best = acc
			best_lag = lag
	if best_lag <= 0 or best <= 0.0:
		return 0.0
	var bpm := 6000.0 / float(best_lag)
	while bpm < 70.0:
		bpm *= 2.0
	while bpm > 180.0:
		bpm /= 2.0
	return snappedf(bpm, 0.1)


## 压缩音频（ogg / mp3，例如分轨）没有可读 PCM 时，用引擎解码一次再降采样。
static func _decode_pcm(path: String) -> Dictionary:
	## 用 AudioStreamWAV 承载解出来的 PCM：播放时设置流会触发引擎一次性初始化（约半秒），
	## 这里先在 WorkerThreadPool 里解码，再一次性交出。mix_audio 按工程采样率（44100）返回帧。
	var stream := SongImport.load_audio(path)
	if not (stream is AudioStream):
		return {}
	var rate := 44100
	var pb := stream.instantiate_playback()
	if pb == null:
		return {}
	var frames_total := int(stream.get_length() * rate)
	if frames_total <= 0:
		return {}
	var out := PackedVector2Array()
	out.resize(frames_total)
	var got := 0
	var chunk := 16384
	while got < frames_total:
		var part: PackedVector2Array = pb.mix_audio(chunk, 2)
		if part.is_empty():
			break
		for v in part:
			if got >= frames_total:
				break
			out[got] = v
			got += 1
	if got < 2:
		return {}
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(got)
	right.resize(got)
	for i in got:
		left[i] = out[i].x
		right[i] = out[i].y
	return {"rate": rate, "left": left, "right": right}


static func clear_cache() -> void:
	_pcm_cache.clear()


static func read_pcm_fast(path: String, full: bool = false) -> Dictionary:
	## 标谱器/游玩模式要反复用波形和检音结果，按「路径 + 修改时间」缓存一次解码结果。
	## 返回 left/right 两位原样采样（挖空要逐帧改），另给一份 10 倍降采样的 mono 只用于画波形。
	var key := "%s|%d|%s" % [path, FileAccess.get_modified_time(path), ("full" if full else "wave")]
	var cached: Variant = _pcm_cache.get(key)
	if cached != null:
		return cached
	var pcm := read_pcm(path)
	if pcm.is_empty():
		pcm = _decode_pcm(path)
	if pcm.is_empty():
		return {}
	var l: PackedFloat32Array = pcm["left"]
	var r: PackedFloat32Array = pcm["right"]
	var factor := 10
	var n2 := int(ceil(float(l.size()) / float(factor)))
	var mono := PackedFloat32Array()
	mono.resize(n2)
	for i in n2:
		var a := i * factor
		var b := mini(l.size(), a + factor)
		var lo := 0.0
		var hi := 0.0
		for k in range(a, b):
			var v := l[k]
			if v < lo:
				lo = v
			elif v > hi:
				hi = v
		mono[i] = hi if hi >= -lo else lo
	# full=false（画波形用）只保留降采样 mono；full=true（挖空用）才带原始左右声道
	var out := {"mono": mono, "mono_rate": int(round(float(pcm["rate"]) / factor)),
		"rate": int(round(float(pcm["rate"]) / factor)),
		"length": float(l.size()) / float(pcm["rate"])}
	if full:
		out["left"] = l
		out["right"] = r
		out["rate"] = pcm["rate"]
	_pcm_cache[key] = out
	return out



## 按列求包络：把 samples 压成 cols 段，每段输出 (min, max)。用于波形与缩略图。
static func envelope(mono: PackedFloat32Array, cols: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(maxi(1, cols))
	var n := mono.size()
	if n == 0 or cols <= 0:
		return out
	var step := float(n) / float(cols)
	for c in cols:
		var a := int(c * step)
		var b := mini(n, int((c + 1) * step))
		if b <= a:
			b = a + 1
		var lo := 0.0
		var hi := 0.0
		for i in range(a, b):
			var v := mono[i]
			if v < lo:
				lo = v
			elif v > hi:
				hi = v
		out[c] = Vector2(lo, hi)
	return out


static func probe_length_pcm(path: String) -> float:
	if path.get_extension().to_lower() != "wav":
		return 0.0
	var pcm := _read_wav(path)
	if pcm.is_empty():
		return 0.0
	return float(pcm["left"].size()) / float(pcm["rate"])


static func _read_wav(path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 44:
		return {}
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF":
		return {}

	var rate := 44100
	var channels := 2
	var bits := 16
	var data_off := -1
	var data_len := 0

	var i := 12
	while i + 8 <= bytes.size():
		var id := bytes.slice(i, i + 4).get_string_from_ascii()
		var size := bytes.decode_s32(i + 4)
		if id == "fmt ":
			var fmt := bytes.decode_u16(i + 8)
			channels = bytes.decode_u16(i + 10)
			rate = bytes.decode_u32(i + 12)
			bits = bytes.decode_u16(i + 22)
			if fmt == 0xFFFE and size >= 40:
				bits = bytes.decode_u16(i + 26)
		elif id == "data":
			data_off = i + 8
			data_len = size
			break
		i += 8 + size
	if data_off < 0:
		return {}

	var frames := data_len / (channels * (bits / 8))
	var left := PackedFloat32Array()
	left.resize(frames)
	var right := PackedFloat32Array()
	right.resize(frames)

	if bits == 16:
		for f in frames:
			var o := data_off + f * channels * 2
			left[f] = bytes.decode_s16(o) / 32768.0
			right[f] = bytes.decode_s16(o + 2) / 32768.0 if channels > 1 else left[f]
	elif bits == 24:
		for f in frames:
			var o := data_off + f * channels * 3
			var v := bytes[o] | (bytes[o + 1] << 8) | (bytes[o + 2] << 16)
			if v & 0x800000:
				v -= 0x1000000
			left[f] = v / 8388608.0
			right[f] = left[f]
	elif bits == 32:
		var is_float := true
		for f in frames:
			var o := data_off + f * channels * 4
			if is_float:
				left[f] = bytes.decode_float(o)
			else:
				left[f] = bytes.decode_s32(o) / 2147483648.0
			right[f] = left[f]
	else:
		# 8-bit / 其它位宽：退化为按 16bit 读，够用来估 BPM
		for f in frames:
			var o := data_off + f * channels * (bits / 8)
			if o + 1 < bytes.size():
				left[f] = bytes.decode_s16(o) / 32768.0
				right[f] = left[f]

	return {"rate": rate, "left": left, "right": right}


static func load_pcm_stream(stream: AudioStream) -> float:
	## 让一个流在 AudioServer 上离线跑一遍，返回它的时长。
	## 分析需要逐样本访问 PCM，而 ogg/mp3 的 PCM 只存在于解码器内部，
	## GDScript 拿不到；所以压缩格式走"时长已知、谱面由编辑器手标"的路径。
	return stream.get_length() if stream is AudioStream else 0.0


# ---------------------------------------------------------------- analysis

static func _frames(samples: PackedFloat32Array, sr: int) -> Dictionary:
	var hop := maxi(1, int(sr * HOP))
	var n := samples.size() / hop
	var energy := PackedFloat32Array()
	energy.resize(n)
	for i in n:
		var s := 0.0
		var base := i * hop
		for k in hop:
			var v := samples[base + k]
			s += v * v
		energy[i] = sqrt(s / hop)
	# 起音包络：只看能量突增
	var onset := PackedFloat32Array()
	onset.resize(n)
	for i in range(1, n):
		onset[i] = maxf(0.0, energy[i] - energy[i - 1])
	return {"energy": energy, "onset": onset, "hop_energy": onset}


static func _estimate_bpm(onset: PackedFloat32Array, hop: float) -> float:
	if onset.size() < 64:
		return 120.0
	# 去均值后自相关
	var mean := 0.0
	for v in onset:
		mean += v
	mean /= onset.size()
	var x := PackedFloat32Array()
	x.resize(onset.size())
	for i in onset.size():
		x[i] = onset[i] - mean

	var min_lag := int(60.0 / MAX_BPM / hop)
	var max_lag := int(60.0 / MIN_BPM / hop)
	var best_lag := min_lag
	var best := -INF
	for lag in range(min_lag, maxi(min_lag + 1, max_lag)):
		var s := 0.0
		for i in range(0, x.size() - lag):
			s += x[i] * x[i + lag]
		s /= float(x.size() - lag)
		if s > best:
			best = s
			best_lag = lag
	return 60.0 / (best_lag * hop)


static func _band(samples: PackedFloat32Array, sr: int, lo: float, hi: float) -> PackedFloat32Array:
	## 用两次一阶高低通近似一个带通，够用来做"低频/中频/高频"的相对比较。
	var hop := maxi(1, int(sr * HOP))
	var n := samples.size() / hop
	var out := PackedFloat32Array()
	out.resize(n)

	var lp_a := exp(-TAU * hi / float(sr))
	var lp_b := exp(-TAU * lo / float(sr))
	var low := 0.0
	var lower := 0.0
	for f in n:
		var s := 0.0
		var base := f * hop
		for k in hop:
			var v := samples[base + k]
			low = (1.0 - lp_a) * v + lp_a * low          # 低通到 hi
			lower = (1.0 - lp_b) * v + lp_b * lower      # 低通到 lo
			var band := low - lower                      # 两者之差 ≈ lo..hi
			s += band * band
		out[f] = sqrt(s / hop)
	return out


static func _pick(band: PackedFloat32Array, hop: float, min_gap: float, median_ratio: float) -> Array:
	## 相对重音：能量比前后 0.5 秒的中位数高出 median_ratio 倍，才算一个音符。
	var out: Array = []
	var n := band.size()
	if n == 0:
		return out
	var win := int(0.5 / hop)
	var last := -INF
	for i in range(1, n - 1):
		var e := band[i]
		var a := maxi(0, i - win)
		var b := mini(n, i + win)
		var vals := Array(band.slice(a, b))
		vals.sort()
		var med: float = vals[vals.size() / 2]
		if e < med * median_ratio:
			continue
		if e < band[i - 1] or e < band[i + 1]:
			continue                     # 只要局部峰
		var t := i * HOP
		if t - last < min_gap:
			continue
		last = t
		out.append({"t": snappedf(t, 0.01), "dur": 0.25, "type": "tap"})
	return out
