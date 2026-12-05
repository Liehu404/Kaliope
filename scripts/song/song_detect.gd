class_name SongDetect
extends RefCounted
## 自动检音：从一条分轨里找出"敲击 / 起音"的时间点，作为标谱的候选音符。
## 只是候选，真正的谱面仍然由人在标谱器里确认；检音结果写进 chart["detected"]。
##
## 做法（纯 GDScript，够标谱用）：
##   1. PCM 混成单声道，按 HOP 切帧，算每帧 RMS
##   2. 起音强度 = 这一帧比前 30 帧的基线高出多少（只取正向跃升）
##   3. 找局部峰 + 最小间隔去重（鼓 60 ms，旋律 90 ms）
##   4. 按强度排序保留前 keep 比例，作为候选

const HOP := 0.01          # 10 ms 一帧
const BASE := 30           # 基线回看帧数（300 ms）
const REFRACTORY := {"drums": 0.06, "bass": 0.09, "other": 0.09, "mix": 0.08}
const KEEP := {"drums": 0.65, "bass": 0.6, "other": 0.6, "mix": 0.65}


static func detect(path: String, part: String = "mix", decoder: Node = null) -> Array:
	## 返回 [{t, strength}]，按时间排序。读不到音频返回空。
	var pcm: Dictionary = await SongAnalyze.read_pcm_fast(path, false, decoder)
	if pcm.is_empty():
		return []
	var sr: int = pcm["rate"]
	var mono: PackedFloat32Array = pcm.get("mono", pcm["left"])
	var hop := maxi(1, int(sr * HOP))
	var frames := int(mono.size() / hop)
	if frames < BASE + 4:
		return []

	# 1. 帧能量
	var rms := PackedFloat32Array()
	rms.resize(frames)
	for f in frames:
		var acc := 0.0
		var a := f * hop
		for i in range(a, a + hop, 4):      # 每 4 个样本取一个，足够估价
			var v := mono[i]
			acc += v * v
		rms[f] = sqrt(acc / float(maxi(1, hop / 4)))

	# 1.5 旋律型音轨（贝斯 / 其他）按 1/16 网格取能量峰：
	#     旋律不是明显瞬态，按帧找峰会把同一个音的起音拆成好几段
	if part != "drums":
		return _grid_peaks(rms, part)

	# 2. 起音强度
	var onset := PackedFloat32Array()
	onset.resize(frames)
	var peak := 0.0
	for f in frames:
		var base := 0.0
		var base_hi := 0.0
		var lo := maxi(0, f - BASE)
		for j in range(lo, f):
			base += rms[j]
			base_hi = maxf(base_hi, rms[j])
		base /= float(maxi(1, f - lo))
		# 鼓是瞬态：过去 300ms 里存在明显更高的能量、现在掉下来了，才算一次敲击
		var v := maxf(0.0, rms[f] - base * 1.15)
		if base_hi > rms[f] * 1.6:
			v += (base_hi - rms[f]) * 0.15
		onset[f] = v
		peak = maxf(peak, v)
	if peak <= 1e-5:
		return []

	# 3. 局部峰
	var refractory := int(REFRACTORY.get(part, 0.08) / HOP)
	var cands: Array = []
	for f in range(1, frames - 1):
		var v := onset[f]
		if v <= onset[f - 1] or v < onset[f + 1] or v < peak * 0.08:
			continue
		if not cands.is_empty() and f - int(cands[-1]["f"]) < refractory:
			if v > float(cands[-1]["s"]):
				cands[-1] = {"f": f, "s": v}
			continue
		cands.append({"f": f, "s": v})
	if cands.is_empty():
		return []

	# 4. 只保留够强的候选
	var strengths := cands.map(func(c): return float(c["s"]))
	strengths.sort()
	var cutoff := float(strengths[int(strengths.size() * (1.0 - float(KEEP.get(part, 0.6))))])
	var out: Array = []
	for c in cands:
		if float(c["s"]) >= cutoff:
			out.append({"t": snappedf(float(c["f"]) * HOP, 0.001),
				"strength": snappedf(float(c["s"]) / peak, 0.01)})
	return out


static func _grid_peaks(rms: PackedFloat32Array, part: String) -> Array:
	var frames := rms.size()
	if frames < 8:
		return []
	var mean := 0.0
	for v in rms:
		mean += v
	mean /= float(frames)
	if mean <= 1e-6:
		return []
	# 10ms 帧下的 1/16 网格：诗歌 BPM 110~130 时约 100~130ms；这里固定 120ms，
	# 只用来给出"大概在这里有音"的候选，最终时间以编辑器的网格吸附为准。
	var step := 12
	var cands: Array = []
	var i := 0
	while i < frames:
		var hi := 0.0
		var arg := i
		for k in range(i, mini(i + step, frames)):
			if rms[k] > hi:
				hi = rms[k]
				arg = k
		if hi > mean * 1.5 and hi > 1e-4:
			cands.append({"t": snappedf(float(arg) * HOP, 0.001), "strength": clampf(hi / (mean * 4.0), 0.1, 1.0)})
		i += step
	return cands


## 分离完成的歌：对三轨各检一次音，返回 {drums: [...], bass: [...], other: [...]}
static func detect_stems(id: String, decoder: Node = null) -> Dictionary:
	var out := {}
	for part in ["drums", "bass", "other"]:
		var p := SongLibrary.stem_path(id, part)
		out[part] = (await detect(p, part, decoder)) if p != "" else []
	return out
