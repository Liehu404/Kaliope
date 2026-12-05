extends Node3D
## 导入歌曲的游玩模式：三轨（鼓 / 贝斯与吉他 / 其他与钢琴），和内置演奏共用同一套表现。
##
## 与「开始演奏」一致的部分：
##   同一个现场总谱 HUD（滚动时间轴、主拍、能量轨迹、键盘/鼠标/手柄共用判定）
##   同一个舞台与镜头，乐手会按命中动起来，背景墙随重音冲击
##   段落推进时整套色板一起换色
##
## 缺口规则（KeliPo 的核心玩法）：
##   有 tap / hold 的时间段，这一段的声音必须由玩家「打出来」——不点就听不到
##   玩家打出 perfect / good → 这一段的原声立刻补回来
##   打偏或漏掉 → 这一拍就是缺口，整首歌由玩家和自动演奏共同完成
##
## 有分轨时只为指定乐器留缺口，人声使用独立总线。
## 分轨未就绪时保留挖空后的混音铺底，命中以对应动作的采样补声。

signal finished(completeness: float, hits: int)

const Band := preload("res://scripts/game/phrase_band.gd")
const ChartUI := preload("res://scenes/ui/chart_play.tscn")
const Lib := preload("res://scripts/song/song_library.gd")
const PlayKeys := preload("res://scripts/core/play_keys.gd")
const UI := preload("res://scripts/ui/ui_kit.gd")
const HeadLanesScript := preload("res://scripts/game/head_lanes.gd")

const EARLY := 0.18
const LATE := 0.20
const PERFECT := 0.07
const LANE_NAMES := ["鼓", "吉他", "钢琴"]
const LANE_COLORS := [Color("FF895E"), Color("62DCC0"), Color("B99BFF")]
const LANE_STEM := ["drums", "bass", "other"]
const LANE_ROLE := ["drummer", "bass", "keys"]
const PHASES := ["intro", "verse", "pre", "chorus", "bridge", "solo", "final", "outro"]
## 子轨（动作）→ 采样音色。三条乐器轨各一套：鼓用不同鼓件，吉他/钢琴用不同音高。
const SUB_SAMPLES := [
	["drum_kick", "drum_snare", "drum_hat"],
	["bass_note_29", "bass_note_36", "bass_note_43"],
	["marimba_note_65", "marimba_note_72", "marimba_note_79"],
]
# 挖空窗口：比判定窗口略宽一点，保证「不点就一点也听不到」
const CUT_BEFORE := 0.02
const CUT_AFTER := 0.04
## 漏拍惩罚：一个音符没打中后，该轨额外静音的时长（秒）。到点后原声恢复播放。
## 这是「漏拍明显」和「空档无故静音」之间的折中：够长听得出来，又不会把长空档挖光。
const MISS_SILENCE := 0.6

var rig: CamRig
var stage: Stage
var chart: Dictionary
var heads: HeadLanesScript             # 3D 头顶下落判定
var tracks: Array = []                 # 给 HUD 的行：{id, label, color, free, events[beat]}
var lanes_sec: Array = [[], [], []]    # 判定用：{t, dur, type, judged, hit, quality}
var hits := 0                          # 命中数（PERFECT / GOOD）
var _judged_count := 0
var total := 0
var playing := false
var t := 0.0
var hud: Hud

var _active := false
var _held_by_source := {}              # source -> true（只表示"正按着"）
var _pad_lane := {}                    # device -> 当前选中的乐器轨
var _hold := {}                        # source -> 已按住的长音及其播放器
var _pending_fx: Array[Dictionary] = []
var _beds := {}
var _judge_until := 0.0
var _bpm := 120.0
var _bars := 1
var _finish_t := 0.0
var _look_beat := -1
var _camera_until := -1.0
var _pick_side := 1.0
var _mouse_origin := 0.0

var _lanes: Array = []                 # 3 × AudioStreamPlayer：本条轨的原声，起点对齐 Clock
# 命中补声玩家池：每条轨 4 个播放器轮转，连击时不会互相打断
const GAIN_POOL := 4
var _lanes_gain: Array = []            # 3 × Array[AudioStreamPlayer]
var _samples: Array = []
var _action_streams: Array = []
var _voice: AudioStreamPlayer          # 人声轨（不挖空、不判定）
var _played: Array[Dictionary] = []    # HUD 打点：每条轨一份 {index: true}


func _ready() -> void:
	Input.joy_connection_changed.connect(_joy_connection_changed)


# ---------------------------------------------------------------- start

## 返回 false 表示没法开演（没有音频 / 解码失败），调用方负责提示。
func start(camera: CamRig, venue: Stage, data: Dictionary, audio: String) -> bool:
	rig = camera
	stage = venue
	chart = data.duplicate(true)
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
	chart["bpm"] = _bpm
	_bars = maxi(1, int(ceil(length * _bpm / 60.0 / 4.0)))
	_finish_t = length + 1.2

	_build_data()
	var mixed := await _prepare_beds(audio, stream)
	if is_queued_for_deletion():
		return false
	_build_audio()
	_build_ui()

	var clock: Node = _bus("Clock")
	clock.load_external(chart, audio, mixed if mixed != null else stream)
	clock.set_bed_volume(0.0 if mixed != null else -80.0)
	clock.start_song()
	for player: AudioStreamPlayer in _lanes:
		player.play()
	if _voice != null:
		_voice.play()

	rig.live = true
	rig.set_view("stage")
	if stage != null:
		stage.set_performing(true)
		rig.subject = stage.focus_instrument("guitar")
	_g().set_palette(_palette_at(0.0))
	if stage != null:
		stage.director.external_phase(_palette_at(0.0), _phase_duration())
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
	# 导入谱面无段落标注时，沿用等长的演奏段落。
	return PHASES[clampi(int(at_sec / _phase_duration()), 0, PHASES.size() - 1)]


func _phase_duration() -> float:
	return maxf(1.0, _finish_t - 1.2) / PHASES.size()


# ---------------------------------------------------------------- data

func _build_data() -> void:
	lanes_sec = [[], [], []]
	var list: Array = chart.get("lanes", [])
	for lane in 3:
		var arr: Array = []
		if list.size() > lane:
			for e in list[lane]:
				arr.append({"t": float(e.get("t", 0.0)), "dur": float(e.get("dur", 0.25)),
					"type": str(e.get("type", "tap")), "sub": PlayKeys.chart_action(lane, int(e.get("sub", 0))),
					"judged": false, "hit": false, "quality": ""})
		arr.sort_custom(func(a, b): return a["t"] < b["t"])
		lanes_sec[lane] = arr
	total = lanes_sec[0].size() + lanes_sec[1].size() + lanes_sec[2].size()

	# HUD 用节拍为单位（和内置演奏的 live_score 事件表同构）
	tracks = []
	for lane in 3:
		var events: Array = []
		for i in lanes_sec[lane].size():
			var e: Dictionary = lanes_sec[lane][i]
			e["index"] = i
			events.append({"beat": _beat(float(e["t"])),
				"length": _beat(float(e["dur"])) if str(e["type"]) == "hold" else 0.0,
				"sub": int(e.get("sub", 0))})
		tracks.append({"id": LANE_ROLE[lane], "label": LANE_NAMES[lane],
			"color": LANE_COLORS[lane].to_html(), "free": {}, "events": events,
			"key_hint": PlayKeys.action_hint(lane)})


func _prepare_beds(audio: String, original: AudioStream) -> AudioStream:
	var id := str(chart.get("id", ""))
	if id != "" and Lib.has_stems(id):
		for lane in 3:
			var part: String = LANE_STEM[lane]
			var source := Lib.stem_wav_path(id, part)
			if source == "":
				source = Lib.stem_path(id, part)
			if source == "":
				break
			var bed := await _cut_bed(source, lanes_sec[lane], true)
			if is_queued_for_deletion() or bed == null:
				break
			_beds[lane] = bed
		if _beds.size() == 3:
			return null

	_beds.clear()
	if is_queued_for_deletion():
		return null
	var events: Array = []
	for notes: Array in lanes_sec:
		for event: Dictionary in notes:
			event.erase("clip")
			event.erase("timbre")
		events.append_array(notes)
	if events.is_empty():
		return original
	return await _cut_bed(audio, events, false)


func _build_audio() -> void:
	var sfx := _bus("Sfx")
	for lane in SUB_SAMPLES.size():
		var streams: Array[AudioStream] = []
		for action in PlayKeys.chart_action_count(lane):
			var name: String = SUB_SAMPLES[lane][action]
			var stream: AudioStream = sfx.sample(name) if lane == 0 else load("res://audio/live/" + name + ".ogg")
			streams.append(stream)
		_action_streams.append(streams)
	for lane in _beds:
		var player := AudioStreamPlayer.new()
		player.bus = "Bed"
		player.stream = _beds[lane]
		add_child(player)
		_lanes.append(player)
		var pool: Array[AudioStreamPlayer] = []
		for i in GAIN_POOL:
			var voice := AudioStreamPlayer.new()
			voice.bus = "Inst"
			add_child(voice)
			pool.append(voice)
		_lanes_gain.append(pool)
	if not _beds.is_empty():
		var path := Lib.stem_path(str(chart.get("id", "")), "vocals")
		var vocals: AudioStream = _bus("Clock")._decode(path) if path != "" else null
		if vocals != null:
			_voice = AudioStreamPlayer.new()
			_voice.bus = "Voice"
			_voice.stream = vocals
			add_child(_voice)
	for i in GAIN_POOL:
		var sample_player := AudioStreamPlayer.new()
		sample_player.bus = "Inst"
		add_child(sample_player)
		_samples.append(sample_player)


func _cut_bed(source: String, events: Array, keep_clips: bool) -> AudioStreamWAV:
	var pcm := SongAnalyze.read_pcm(source)
	if pcm.is_empty():
		var decoder := SongDecode.new()
		add_child(decoder)
		pcm = await decoder.decode(source)
		decoder.queue_free()
	if pcm.is_empty() or is_queued_for_deletion():
		return null
	var rate: int = pcm["rate"]
	var left: PackedFloat32Array = pcm["left"]
	var right: PackedFloat32Array = pcm["right"]
	var frames := left.size()
	if frames == 0:
		return null
	var data := PackedByteArray()
	data.resize(frames * 4)
	for k in frames:
		data.encode_s16(k * 4, int(clampf(left[k], -1.0, 1.0) * 32767.0))
		data.encode_s16(k * 4 + 2, int(clampf(right[k], -1.0, 1.0) * 32767.0))

	# 挖空窗口：从本音符起音挖到「下一个音符之前」或「漏拍惩罚时长」，两者取近。
	# 关键：不能让两音之间的长空档被整段挖空——空档里没有可打的音符，
	# 玩家不可能「打中」它，如果一直挖就会无故静音。惩罚只持续一段固定时长，
	# 过了惩罚，该轨原声照常播放。
	# Slice from intact audio first, so neighboring or simultaneous notes still get complete clips.
	var holes: Array[Vector2i] = []
	for i in events.size():
		var event: Dictionary = events[i]
		var at := float(event["t"])
		var a := maxi(0, int((at - CUT_BEFORE) * rate))
		# 惩罚上限：音符本身 + 一段固定静音
		var end_t := at + float(event["dur"]) + MISS_SILENCE
		# 不越过下一个音符：两个音很近时以间隙为准（下一拍自己会接着挖）
		if i + 1 < events.size():
			end_t = minf(end_t, float(events[i + 1]["t"]) - CUT_BEFORE)
		var b := mini(frames, int(end_t * rate))
		if b <= a:
			continue
		holes.append(Vector2i(a, b))
		if keep_clips:
			var clip := _slice_stream(data, rate, a, b)
			event["clip"] = clip
			event["timbre"] = ConcertTimbre.imported(clip)

	for hole: Vector2i in holes:
		for frame in range(hole.x, hole.y):
			data.encode_u32(frame * 4, 0)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = true
	stream.mix_rate = rate
	stream.data = data
	return stream


## 从 16 位立体声字节里切 [a,b) 帧，做成独立的小 AudioStreamWAV
func _slice_stream(data: PackedByteArray, rate: int, a: int, b: int) -> AudioStreamWAV:
	var seg := data.slice(a * 4, b * 4)
	if seg.size() < 8:
		return null
	# 两端各 3ms 淡入淡出，避免爆音
	var frames := seg.size() / 4
	var fade := mini(rate * 3 / 1000, frames / 4)
	for k in fade:
		var g := float(k) / float(maxi(1, fade))
		_scale_frame(seg, k, g)
		_scale_frame(seg, frames - 1 - k, g)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.stereo = true
	w.mix_rate = rate
	w.data = seg
	return w


func _scale_frame(seg: PackedByteArray, frame: int, g: float) -> void:
	var o := frame * 4
	if o < 0 or o + 3 >= seg.size():
		return
	seg.encode_s16(o, int(seg.decode_s16(o) * g))
	seg.encode_s16(o + 2, int(seg.decode_s16(o + 2) * g))


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var overlay := ChartUI.instantiate()
	hud = overlay.get_node("Hud")
	_played = [{}, {}, {}]
	hud.early_window = EARLY
	hud.late_window = LATE
	hud.setup(tracks, _played, [])
	add_child(overlay)
	# 3D 头顶下落判定（判定的视觉焦点）
	heads = HeadLanesScript.new()
	add_child(heads)
	heads.setup(stage, self)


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
		if start < arr.size():
			var b := _beat(float(arr[start]["t"]))
			if b < guide_beat:
				guide_beat = b
				guide_lane = lane
	hud.guide_lane = guide_lane
	hud.guide_beat = guide_beat
	hud.held_lanes.clear()
	for held: Dictionary in _hold.values():
		hud.held_lanes[held["lane"]] = true


# ---------------------------------------------------------------- input

func play_input(ev: InputEvent) -> void:
	if not _active or not playing:
		return
	if ev is InputEventMouseMotion and _held_by_source.has("mouse"):
		var vy := get_viewport().get_visible_rect().size.y
		rig.kick(minf(0.25, absf(_mouse_origin - ev.position.y) / maxf(1.0, vy * 0.15) * 0.2))
		return
	var source := ""
	var lane := -1
	var action := -1               # -1 = 宽松输入（不区分动作）
	var down := false
	if ev is InputEventKey:
		if ev.echo:
			return
		# 动作键：每轨每个动作一个独立数字键（鼓 1/2/3、吉他 4/5/6、钢琴 7/8）
		var ka := PlayKeys.key_action(ev.keycode)
		if ka.x >= 0:
			lane = ka.x
			action = ka.y
		elif ev.keycode == PlayKeys.STRIKE:
			lane = -1              # 空格：宽松，打最近一拍
		else:
			lane = PlayKeys.imported_lane(ev.keycode)   # D / F / J：宽松，打对应轨最近音符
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
		lane = int(_pad_lane.get(ev.device, 0))
		down = ev.pressed
	elif ev is InputEventJoypadButton and ev.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN] and ev.pressed:
		# 选轨状态单独存，不塞进 _held_by_source，否则松开事件永远清不掉
		var cur: int = int(_pad_lane.get(ev.device, 0))
		_pad_lane[ev.device] = posmod(cur + (1 if ev.button_index == JOY_BUTTON_DPAD_DOWN else -1), 3)
		hud.select_pad(ev.device, _pad_lane[ev.device])
		return
	else:
		return
	t = float(_bus("Clock").now())
	if down:
		_press(source, lane, action)
	else:
		_release(source)


## 先按时间窗筛选，再按实际动作择近。宽松输入只获得 GOOD。
func _press(source: String, lane: int, action: int = -1) -> void:
	if _held_by_source.has(source):
		return
	_held_by_source[source] = true
	var best: Dictionary = {}
	var best_dt := INF
	var nearest_eligible: Dictionary = {}
	var nearest_dt := INF
	var best_lane := maxi(lane, 0)
	var nearest_lane := best_lane
	for l in 3:
		if lane >= 0 and l != lane:
			continue
		for i in range(hud.starts[l], lanes_sec[l].size()):
			var event: Dictionary = lanes_sec[l][i]
			var offset := t - float(event["t"])
			if offset < -EARLY:
				break
			if event["judged"] or offset > LATE:
				continue
			var distance := absf(offset)
			if distance < nearest_dt:
				nearest_eligible = event
				nearest_dt = distance
				nearest_lane = l
			if (action < 0 or int(event["sub"]) == action) and distance < best_dt:
				best = event
				best_dt = distance
				best_lane = l

	if not best.is_empty():
		best["hit"] = true
		best["judged"] = true
		var quality := "perfect" if action >= 0 and best_dt <= PERFECT else "good"
		best["quality"] = quality
		hits += 1
		_judged_count += 1
		_played[best_lane][int(best["index"])] = true
		var player := _restore(best_lane, best, quality)
		var timbre: Vector3 = best.get("timbre", ConcertTimbre.sample(SUB_SAMPLES[best_lane][int(best["sub"])]))
		if str(best["type"]) == "hold":
			_hold[source] = {"lane": best_lane, "end": t + float(best["dur"]), "player": player, "clip": best.get("clip")}
		_pending_fx.append({"lane": best_lane, "action": int(best["sub"]), "quality": quality,
			"offset": t - float(best["t"]), "timbre": timbre})
		return

	var played_action := maxi(action, 0)
	_play_sample(nearest_lane, played_action)
	var label := "WRONG" if action >= 0 and not nearest_eligible.is_empty() else "MISS"
	_pending_fx.append({"lane": nearest_lane, "action": played_action, "quality": label})


func _flush_fx() -> void:
	for event: Dictionary in _pending_fx:
		var lane: int = event["lane"]
		var action: int = event["action"]
		var quality: String = event["quality"]
		if quality == "perfect" or quality == "good":
			hud.strike(lane, true, float(event["offset"]))
			if heads != null:
				heads.flash(lane, true)
			_action_fx(lane, action, quality, event["timbre"])
			if stage != null:
				stage.accent_combo(hud.combo)
			rig.kick(0.08)
			_judge(quality.to_upper())
		else:
			_react(lane, 0.35, StageVfx.Hit.MISS, _drum_piece(lane, action))
			if heads != null:
				heads.flash(lane, false)
			hud.miss(lane, quality)
			rig.kick(0.03)
			_judge(quality)
	_pending_fx.clear()


func _judge(label: String) -> void:
	_judge_until = t + 0.70
	hud.set_judge(label, UI.ACID if label == "PERFECT" else UI.PAPER)


## 不同子轨 = 不同输入动作，命中时给不同的画面/触感反馈：
##   动作 1（重击） 大幅冲击 + 闪光 + 震屏
##   动作 2（普通） 中幅冲击
##   动作 3（轻点） 小幅、只闪一下
func _action_fx(lane: int, action: int, quality: String, timbre: Vector3) -> void:
	var g := _g()
	var strength: float
	match clampi(action, 0, 2):
		0:
			strength = 1.0 if quality == "perfect" else 0.85
			g.call("flash_screen", 0.18)
			g.call("add_shake", 0.35)
			g.call("punch", 1.3)
		1:
			strength = 0.8
			g.call("add_shake", 0.15)
			g.call("punch", 0.9)
		2:
			strength = 0.55
			g.call("punch", 0.55)
	var hit := StageVfx.Hit.PERFECT if quality == "perfect" else StageVfx.Hit.GOOD
	_react(lane, strength, hit, _drum_piece(lane, action), timbre)


func _drum_piece(lane: int, action: int) -> String:
	return ["kick", "snare", "hat"][action] if lane == 0 else ""


func _release(source: String) -> void:
	_held_by_source.erase(source)
	var held: Dictionary = _hold.get(source, {})
	_hold.erase(source)
	if not held.is_empty():
		var player: AudioStreamPlayer = held["player"]
		if player != null and player.stream == held["clip"] and t < float(held["end"]):
			player.stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		for source: String in _held_by_source.keys():
			_release(source)


func _joy_connection_changed(device: int, connected: bool) -> void:
	if not connected:
		_release("pad%d" % device)
		_pad_lane.erase(device)
		if is_instance_valid(hud):
			hud.select_pad(device, -1)


func _react(lane: int, strength: float, hit: int, drum_piece := "", timbre := ConcertTimbre.UNKNOWN) -> void:
	if stage == null:
		return
	var m = stage.members.get(LANE_ROLE[clampi(lane, 0, 2)])
	if m == null:
		return
	_pick_side *= -1.0
	var gesture := lane
	if lane == 0:
		gesture = {"kick": 3, "snare": 2, "hat": 2}.get(drum_piece, lane)
	m.play(gesture, strength, _pick_side)
	stage.strike(m, strength, hud.colors[lane], hit, drum_piece, lane, timbre, hud.combo)
	if _camera_until < t:
		rig.subject = stage.focus_instrument(LANE_STEM[lane] if lane < 2 else "keys")
		_camera_until = t + 60.0 / _bpm * 3.0


# ---------------------------------------------------------------- holes

## A hit starts its own isolated clip synchronously on the input frame.
func _restore(lane: int, ev: Dictionary, quality: String) -> AudioStreamPlayer:
	var clip: AudioStreamWAV = ev.get("clip", null) as AudioStreamWAV
	if clip != null and lane < _lanes_gain.size():
		var player: AudioStreamPlayer = _free_player(_lanes_gain[lane])
		player.stream = clip
		player.volume_db = -1.0 if quality == "perfect" else -3.5
		player.play(CUT_BEFORE if float(ev["t"]) >= CUT_BEFORE else float(ev["t"]))
		return player
	_play_sample(lane, int(ev.get("sub", 0)))
	return null


## 在池里挑一个没在播的播放器；全在播就退回队列里最老的那个（轮转）。
func _free_player(pool: Array) -> AudioStreamPlayer:
	for q: AudioStreamPlayer in pool:
		if not q.playing:
			return q
	var oldest: AudioStreamPlayer = pool[0]
	for q: AudioStreamPlayer in pool:
		if q.get_playback_position() > oldest.get_playback_position():
			oldest = q
	return oldest


func _play_sample(lane: int, action: int = 0) -> void:
	var stream: AudioStream = _action_streams[lane][action]
	if stream == null:
		return
	var s: AudioStreamPlayer = _free_player(_samples)
	s.stream = stream
	s.volume_db = -8.0
	s.pitch_scale = 1.0
	s.play()


# ---------------------------------------------------------------- per-frame

func _process(_dt: float) -> void:
	if not _active:
		return
	t = float(_bus("Clock").now())
	_flush_fx()
	_expire()
	_refresh()
	_g().set("energy", minf(1.0, float(_judged_count) / maxf(1.0, float(total))))
	if _judge_until > 0.0 and t > _judge_until:
		_judge_until = 0.0
		hud.set_judge("", UI.PAPER)
	var pal := _palette_at(t)
	var visual_beat := floori(_beat(t) + 0.0001)
	if stage != null and visual_beat != _look_beat:
		_look_beat = visual_beat
		stage.director.external_phase(_palette_at(visual_beat * 60.0 / _bpm), _phase_duration())
	if pal != str(_g().get("pal_key")):
		_g().set_palette(pal)
		if stage != null:
			stage.accent_section()
	if t >= _finish_t:
		_finish()


func _expire() -> void:
	for lane in 3:
		for i in range(hud.starts[lane], lanes_sec[lane].size()):
			var event: Dictionary = lanes_sec[lane][i]
			if t <= float(event["t"]) + LATE:
				break
			if not event["judged"]:
				event["judged"] = true
				_judged_count += 1
				hud.miss(lane)
				if heads != null:
					heads.flash(lane, false)
	for source: String in _hold.keys():
		if t >= float(_hold[source]["end"]):
			_hold.erase(source)


# ---------------------------------------------------------------- finish

func close() -> void:
	_active = false
	playing = false
	_pending_fx.clear()
	_hold.clear()
	_held_by_source.clear()
	_stop_audio()
	_bus("Clock").stop()
	_bus("Clock").set_bed_volume(0.0)
	_bus("Clock").load_builtin()
	_g().set("energy", 0.0)
	rig.live = false
	rig.subject = null
	if stage != null:
		stage.set_performing(false)
	queue_free()


func _finish() -> void:
	close()
	finished.emit(float(hits) / maxf(1.0, float(total)), hits)


func _stop_audio() -> void:
	if _voice != null:
		_voice.stop()
	for p in _lanes:
		p.stop()
	for pool in _lanes_gain:
		for q: AudioStreamPlayer in pool:
			q.stop()
	for s: AudioStreamPlayer in _samples:
		s.stop()
