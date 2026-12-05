extends Node3D
## 导入歌曲的游玩模式：三轨（鼓 / 贝斯与吉他 / 其他与钢琴），和内置演奏共用同一套表现。
##
## 与「开始演奏」一致的部分：
##   同一个现场总谱 HUD（滚动时间轴、主拍、能量轨迹、键盘/鼠标/手柄共用判定）
##   同一个舞台与镜头，乐手会按命中动起来，背景墙随重音冲击
##   段落推进时整套色板一起换色
##
## 缺口规则（KeliPo 的核心玩法）：
##   某条轨在某个时间段有 tap / hold → 这一段的原声被挖空
##   玩家在缺口处打出 perfect / good → 这一段的原声立刻补回来
##   打偏或漏掉 → 这一拍就是缺口，整首歌由玩家和自动演奏共同完成
##
## 音频来源：
##   有 demucs 分轨时，三条轨各播自己的分轨（鼓 / 贝斯 / 其他），缺口只挖对应乐器；
##   补声用同一条分轨的一次性播放层。
##   没有分轨时原曲由 Clock 的 bed 播，命中/失手用采样补声示意。

signal finished(completeness: float, hits: int)

const Band := preload("res://scripts/game/phrase_band.gd")
const LIVE := preload("res://data/live_score.json")
const Lib := preload("res://scripts/song/song_library.gd")

const EARLY := 0.18
const LATE := 0.20
const PERFECT := 0.07
const LANE_KEYS := [KEY_D, KEY_F, KEY_J]
const LANE_NAMES := ["鼓", "吉他", "钢琴"]
const LANE_COLORS := [Color("FF895E"), Color("62DCC0"), Color("B99BFF")]
const LANE_STEM := ["drums", "bass", "other"]
const LANE_ROLE := ["drummer", "bass", "keys"]
const SAMPLE_NAMES := ["drum_kick", "drum_snare", "drum_hat"]

var rig: CamRig
var stage: Stage
var chart: Dictionary
var tracks: Array = []                 # 给 HUD 的行：{id, label, color, free, events[beat]}
var lanes_sec: Array = [[], [], []]    # 判定用：{t, dur, type, judged, hit, quality}
var hits := 0                          # perfect 数
var total := 0
var playing := false
var t := 0.0
var hud := Hud.new()

var _active := false
var _held_by_source := {}              # source -> lane
var _hold := {}                        # lane -> event（长按中）
var _bpm := 120.0
var _bars := 1
var _finish_t := 0.0
var _impact := 0.0
var _camera_until := -1.0
var _pick_side := 1.0
var _mouse_origin := 0.0

var _stems := false
var _lanes: Array = []                 # 3 × AudioStreamPlayer：本条轨的原声，起点对齐 Clock
var _lanes_gain: Array = []            # 3 × AudioStreamPlayer：命中后补回来的那一段
var _samples: AudioStreamPlayer
var _started := false
var _played: Array = []                # HUD 打点：每条轨一份 {index: true}


# ---------------------------------------------------------------- start

## 返回 false 表示没法开演（没有音频 / 解码失败），调用方负责提示。
func start(camera: CamRig, venue: Stage, data: Dictionary, audio: String) -> bool:
	rig = camera
	stage = venue
	chart = data
	var stream: AudioStream = _bus("Clock")._decode(audio)
	if stream == null:
		push_error("[ChartPerformance] 无法解码音频：%s" % audio)
		return false

	var length := float(chart.get("length", 0.0))
	if length <= 0.0:
		length = stream.get_length()
		chart["length"] = length
	_bpm = float(chart.get("bpm", 120.0))
	if _bpm <= 0.0:
		_bpm = 120.0
	_bars = maxi(1, int(ceil(length * _bpm / 60.0 / 4.0)))
	_finish_t = length + 1.2

	_build_data()
	_build_audio(audio)
	_build_ui()

	var clock: Node = _bus("Clock")
	clock.load_external(chart, audio)
	clock.set("length", length)
	clock.set_bars(_bars)
	clock.start_song()

	rig.live = true
	rig.set_view("stage")
	if stage != null:
		stage.set_performing(true)
		stage.show_poster("KALIOPE", "", "num")
		rig.subject = stage.focus_instrument("guitar")
	_g().set_palette(_palette_at(0.0))
	_active = true
	playing = true
	t = 0.0
	_refresh()
	return true


func _bus(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _g() -> Node:
	return _bus("G")


func _beat(sec: float) -> float:
	return sec * _bpm / 60.0


func _palette_at(at_sec: float) -> String:
	# 和内置曲目一样按段落换色：一首歌均分成九段，沿用九套现场配色
	var keys := ["intro", "verse", "pre", "chorus", "bridge", "solo", "final", "outro"]
	var dur := maxf(1.0, _finish_t - 1.2)
	return keys[clampi(int(at_sec / dur * keys.size()), 0, keys.size() - 1)]


# ---------------------------------------------------------------- data

func _build_data() -> void:
	lanes_sec = [[], [], []]
	var list: Array = chart.get("lanes", [])
	for lane in 3:
		var arr: Array = []
		if list.size() > lane:
			for e in list[lane]:
				arr.append({"t": float(e.get("t", 0.0)), "dur": float(e.get("dur", 0.25)),
					"type": str(e.get("type", "tap")), "judged": false, "hit": false, "quality": ""})
		arr.sort_custom(func(a, b): return a["t"] < b["t"])
		lanes_sec[lane] = arr
	total = lanes_sec[0].size() + lanes_sec[1].size() + lanes_sec[2].size()

	# HUD 用节拍为单位（和内置演奏的 live_score 事件表同构）
	tracks = []
	for lane in 3:
		var events: Array = []
		for e in lanes_sec[lane]:
			events.append({"beat": _beat(float(e["t"])),
				"length": _beat(float(e["dur"])) if str(e["type"]) == "hold" else 0.0})
		tracks.append({"id": LANE_ROLE[lane], "label": LANE_NAMES[lane],
			"color": LANE_COLORS[lane].to_html(), "free": {}, "events": events})


func _build_audio(audio: String) -> void:
	var sid := str(chart.get("id", ""))
	_stems = sid != "" and Lib.has_stems(sid)
	if _stems:
		for lane in 3:
			var src := Lib.stem_path(sid, LANE_STEM[lane])
			var stream: AudioStream = _bus("Clock")._decode(src) if src != "" else null
			var p := AudioStreamPlayer.new()
			p.bus = "Bed"
			p.stream = stream
			add_child(p)
			_lanes.append(p)
			var q := AudioStreamPlayer.new()
			q.bus = "Inst"
			q.stream = stream
			add_child(q)
			_lanes_gain.append(q)
	_samples = AudioStreamPlayer.new()
	_samples.bus = "Inst"
	add_child(_samples)


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 65
	add_child(overlay)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(hud)
	_played = [{}, {}, {}]
	hud.setup(tracks, _played, LIVE.data.get("bed", []))


func _next_unplayed(lane: int, beat: float) -> int:
	var arr: Array = lanes_sec[lane]
	for i in arr.size():
		var e: Dictionary = arr[i]
		if e["judged"]:
			continue
		if _beat(float(e["t"])) > beat + 1.0:
			return -1
		return i if _beat(float(e["t"])) >= beat - LATE else -1
	return -1


func _refresh() -> void:
	var beat := _beat(t)
	hud.beat = beat
	hud.bar = clampi(int(beat / 4.0) + 1, 1, _bars)
	hud.section_name = "第 %02d 小节" % hud.bar
	hud.bar = mini(hud.bar, _bars)
	hud.hits = hits
	hud.starts.resize(3)
	var guide_lane := -1
	var guide_beat := INF
	for lane in 3:
		var arr: Array = lanes_sec[lane]
		var start := 0
		while start < arr.size() and arr[start]["judged"]:
			start += 1
		hud.starts[lane] = start
		for i in arr.size():
			if arr[i]["hit"]:
				_played[lane][i] = true
		if start < arr.size():
			var b := _beat(float(arr[start]["t"]))
			if b < guide_beat:
				guide_beat = b
				guide_lane = lane
	hud.guide_lane = guide_lane
	hud.guide_beat = guide_beat
	hud.held_lanes.clear()
	for lane in _hold:
		hud.held_lanes[lane] = true


# ---------------------------------------------------------------- input

func play_input(ev: InputEvent) -> void:
	if not _active or not playing:
		return
	if ev is InputEventMouseMotion and _held_by_source.has("mouse"):
		var vy := get_viewport().get_visible_rect().size.y
		_impact = maxf(_impact, minf(0.25, absf(_mouse_origin - ev.position.y) / (vy * 0.15) * 0.2))
		return
	var source := ""
	var lane := -1
	var down := false
	if ev is InputEventKey:
		if ev.echo:
			return
		lane = LANE_KEYS.find(ev.keycode)
		if lane < 0:
			return
		source = "key%d" % ev.keycode
		down = ev.pressed
	elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		source = "mouse"
		lane = hud.lane_at(ev.position)
		if ev.pressed and lane < 0 and hud.on_score(ev.position):
			return
		if ev.pressed:
			_mouse_origin = ev.position.y
		down = ev.pressed
	elif ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_A:
		source = "pad%d" % ev.device
		lane = int(_held_by_source.get("pad_lane", 0))
		down = ev.pressed
	elif ev is InputEventJoypadButton and ev.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN] and ev.pressed:
		var cur: int = int(_held_by_source.get("pad_lane", 0))
		_held_by_source["pad_lane"] = posmod(cur + (1 if ev.button_index == JOY_BUTTON_DPAD_DOWN else -1), 3)
		return
	else:
		return
	if down:
		_press(source, lane)
	else:
		_release(source)


func _press(source: String, lane: int) -> void:
	if _held_by_source.has(source):
		return
	var best: Dictionary = {}
	var best_dt := INF
	var best_lane := lane
	for l in 3:
		if lane >= 0 and l != lane:
			continue
		for e in lanes_sec[l]:
			if e["judged"] or e["hit"]:
				continue
			var dt: float = absf(float(e["t"]) - t)
			if dt < best_dt:
				best_dt = dt
				best = e
				best_lane = l
	_held_by_source[source] = maxi(best_lane, 0)
	if not best.is_empty() and best_dt <= EARLY + LATE:
		# 命中：perfect / good 才把这一段的声音补回来
		best["hit"] = true
		best["judged"] = true
		best["quality"] = "perfect" if best_dt <= PERFECT else "good"
		if best["quality"] == "perfect":
			hits += 1
		_restore(best_lane, float(best["t"]), float(best["dur"]), str(best["quality"]))
		if str(best["type"]) == "hold":
			_hold[best_lane] = best
		hud.strike(best_lane, best_dt <= PERFECT)
		_impact = maxf(_impact, 0.36 if best["quality"] == "perfect" else 0.22)
		_react(best_lane)
		rig.kick(0.08)
	else:
		# 打偏：这一拍留缺口，只给一声很轻的反馈
		_play_sample(best_lane)
		_react(best_lane)
		rig.kick(0.03)
	_refresh()


func _release(source: String) -> void:
	_held_by_source.erase(source)


func _react(lane: int) -> void:
	if stage == null:
		return
	var m = stage.members.get(LANE_ROLE[clampi(lane, 0, 2)])
	if m == null:
		return
	_pick_side *= -1.0
	m.play(lane, 0.9, _pick_side)
	if _camera_until < t:
		rig.subject = stage.focus_instrument(LANE_ROLE[clampi(lane, 0, 2)])
		_camera_until = t + 60.0 / _bpm * 3.0


# ---------------------------------------------------------------- holes

## 命中后补回这一段时间里该轨的原声。
## 做法：这条轨的分轨在 t 时刻正在播「挖空」的那一段（即原声的瞬时被暂时压低），
## 这里用同一条分轨的独立播放器，从「事件开始」那一刻开始放，和主线叠在一起，
## 于是缺口被刚好补上；perfect 补得更响，good 稍轻。
func _restore(lane: int, at: float, dur: float, quality: String) -> void:
	if _stems and lane < _lanes_gain.size():
		var q: AudioStreamPlayer = _lanes_gain[lane]
		if q.stream == null:
			_play_sample(lane)
			return
		var offset := maxf(0.0, at - t)
		q.volume_db = -1.0 if quality == "perfect" else -3.5
		q.play(offset)
		return
	_play_sample(lane)


func _play_sample(lane: int) -> void:
	var sfx := _bus("Sfx")
	if sfx == null or _samples == null:
		return
	var stream: AudioStream = sfx.call("sample", SAMPLE_NAMES[clampi(lane, 0, 2)])
	if stream == null:
		return
	_samples.stream = stream
	_samples.volume_db = -8.0
	_samples.pitch_scale = 1.0
	_samples.play()
	_g().punch(0.5)
	_g().add_shake(0.1)


# ---------------------------------------------------------------- per-frame

func _process(dt: float) -> void:
	if not _active:
		return
	t = float(_bus("Clock").t)
	_expire()
	if _stems and not _started:
		# 原曲（Clock 的 bed）已经在播；三条分轨同步从 0 开始
		for p in _lanes:
			if p.stream is AudioStream and not p.playing:
				p.play(0.0)
		_started = true
	_refresh()
	hud.beat = _beat(t)
	_impact = move_toward(_impact, 0.0, dt * 1.9)
	if stage != null and stage.wall_mat != null:
		stage.wall_mat.set_shader_parameter("impact", _impact)
	_g().set("energy", minf(1.0, float(_judged()) / maxf(1.0, float(total))))
	var pal := _palette_at(t)
	if pal != str(_g().get("pal_key")):
		_g().set_palette(pal)
	if t >= _finish_t:
		_finish()


func _judged() -> int:
	var n := 0
	for lane in 3:
		for e in lanes_sec[lane]:
			if e["judged"]:
				n += 1
	return n


func _expire() -> void:
	for lane in 3:
		for e in lanes_sec[lane]:
			if not e["judged"] and t > float(e["t"]) + LATE:
				e["judged"] = true
		var held: Variant = _hold.get(lane)
		if held != null and t > float(held["t"]) + float(held["dur"]) + LATE:
			_hold.erase(lane)


# ---------------------------------------------------------------- finish

func close() -> void:
	_active = false
	playing = false
	_stop_audio()
	_bus("Clock").stop()
	_bus("Clock").load_builtin()
	_g().set("energy", 0.0)
	rig.live = false
	rig.subject = null
	if stage != null:
		stage.set_performing(false)
	queue_free()


func _finish() -> void:
	playing = false
	_active = false
	_stop_audio()
	_bus("Clock").stop()
	var done := 0
	for lane in 3:
		for e in lanes_sec[lane]:
			if e["hit"]:
				done += 1
	finished.emit(float(done) / maxf(1.0, float(total)), done)
	queue_free()


func _stop_audio() -> void:
	for p in _lanes:
		p.stop()
	for q in _lanes_gain:
		q.stop()
	if _samples != null:
		_samples.stop()
