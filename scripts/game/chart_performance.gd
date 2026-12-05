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
## 音频来源（v2）：
##   主音源是每条分轨自己的、已经「在标签处挖空」的 bed（见 build_bed）；
##   原曲（Clock 的 bed）只用来跟时钟，外加命中时补那一段原声，默认静音。
##   没有分轨时退化为：原曲静音 + 标签处挖空 + 命中用采样补声。

signal finished(completeness: float, hits: int)

const Band := preload("res://scripts/game/phrase_band.gd")
const ChartUI := preload("res://scenes/ui/chart_play.tscn")
const Lib := preload("res://scripts/song/song_library.gd")
const PlayKeys := preload("res://scripts/core/play_keys.gd")

const EARLY := 0.18
const LATE := 0.20
const PERFECT := 0.07
const LANE_KEYS := [KEY_D, KEY_F, KEY_J]
## 每条乐器轨的动作数量（与标谱器 PlayKeys.LANE_ACTIONS 一致）
const LANE_ACTIONS := [3, 3, 2]
const LANE_NAMES := ["鼓", "吉他", "钢琴"]
const LANE_COLORS := [Color("FF895E"), Color("62DCC0"), Color("B99BFF")]
const LANE_STEM := ["drums", "bass", "other"]
const LANE_ROLE := ["drummer", "bass", "keys"]
const SAMPLE_NAMES := ["drum_kick", "drum_snare", "drum_hat"]
const G_PLAYER_COLORS := 6
## 子轨（动作）→ 采样音色。三条乐器轨各一套：鼓用不同鼓件，吉他/钢琴用不同音高。
const SUB_SAMPLES := [
	["drum_kick", "drum_snare", "drum_hat"],
	["bass_note_29", "bass_note_36", "bass_note_43"],
	["marimba_note_65", "marimba_note_72", "marimba_note_79"],
]
# 挖空窗口：比判定窗口略宽一点，保证「不点就一点也听不到」
const CUT_BEFORE := 0.02
const CUT_AFTER := 0.04

var rig: CamRig
var stage: Stage
var chart: Dictionary
var tracks: Array = []                 # 给 HUD 的行：{id, label, color, free, events[beat]}
var lanes_sec: Array = [[], [], []]    # 判定用：{t, dur, type, judged, hit, quality}
var hits := 0                          # perfect 数
var total := 0
var playing := false
var t := 0.0
var hud: Hud

var _active := false
var _held_by_source := {}              # source -> true（只表示"正按着"）
var _pad_lane := {}                    # device -> 当前选中的乐器轨
var _hold := {}                        # lane -> event（长按中）
var _bpm := 120.0
var _bars := 1
var _finish_t := 0.0
var _camera_until := -1.0
var _pick_side := 1.0
var _mouse_origin := 0.0

var _stems := false
var _lanes: Array = []                 # 3 × AudioStreamPlayer：本条轨的原声，起点对齐 Clock
# 命中补声玩家池：每条轨 4 个播放器轮转，连击时不会互相打断
const GAIN_POOL := 4
var _lanes_gain: Array = []            # 3 × Array[AudioStreamPlayer]
var _gain_pool: Array = []             # 采样补声池（空击/打偏/无分轨）
var _samples: Array = []
var _samples_next := 0
var _voice: AudioStreamPlayer          # 人声轨（不挖空、不判定）
var _no_vocals := false                # 分轨里没有人声时的降级标记
var _started := false
var _bed_tracked := false
var _played: Array[Dictionary] = []                # HUD 打点：每条轨一份 {index: true}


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
	await _make_beds()
	if is_queued_for_deletion():
		return false
	_apply_beds()
	_build_ui()

	var clock: Node = _bus("Clock")
	clock.load_external(chart, audio)
	clock.set("length", length)
	clock.set_bars(_bars)
	clock.start_song()
	# 原曲只当时钟与补声素材：不静音的话玩家不点也会整首歌自己放完
	clock.set_bed_volume(-80.0)

	rig.live = true
	rig.set_view("stage")
	if stage != null:
		stage.set_performing(true)
		stage.show_poster(stage.title_text, str(chart.get("title", "")), "num")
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
					"type": str(e.get("type", "tap")), "sub": int(e.get("sub", 0)),
					"judged": false, "hit": false, "quality": ""})
		arr.sort_custom(func(a, b): return a["t"] < b["t"])
		lanes_sec[lane] = arr
	total = lanes_sec[0].size() + lanes_sec[1].size() + lanes_sec[2].size()

	# HUD 用节拍为单位（和内置演奏的 live_score 事件表同构）
	tracks = []
	for lane in 3:
		var events: Array = []
		for e in lanes_sec[lane]:
			events.append({"beat": _beat(float(e["t"])),
				"length": _beat(float(e["dur"])) if str(e["type"]) == "hold" else 0.0,
				"sub": int(e.get("sub", 0))})
		tracks.append({"id": LANE_ROLE[lane], "label": LANE_NAMES[lane],
			"color": LANE_COLORS[lane].to_html(), "free": {}, "events": events,
			"acts": LANE_ACTIONS[lane], "key_hint": PlayKeys.action_hint(lane)})


##   bed   = 分轨里把所有标签段挖空的版本（全程播放，缺口就是玩家要补的地方）
##   slice = 分轨原样（命中时从标签起点开始放，正好补回那一段）
func _build_audio(audio: String) -> void:
	var sid := str(chart.get("id", ""))
	_stems = sid != "" and Lib.has_stems(sid)
	_bed_tracked = _stems
	if _stems:
		for lane in 3:
			var src := Lib.stem_path(sid, LANE_STEM[lane])
			var full: AudioStream = _bus("Clock")._decode(src) if src != "" else null
			if full == null:
				continue
			var p := AudioStreamPlayer.new()
			p.bus = "Bed"
			p.stream = _beds[lane] if _beds.has(lane) else full
			if not _beds.has(lane):
				p.volume_db = -80.0      # 没法挖空时：整条静音，命中只用采样音，绝不重播整轨
			add_child(p)
			_lanes.append(p)
			# 每条轨一个补声池：命中时取空闲的那个 play，不打断正在响的
			var pool: Array = []
			for _i in GAIN_POOL:
				var q := AudioStreamPlayer.new()
				q.bus = "Inst"
				add_child(q)
				pool.append(q)
			_lanes_gain.append(pool)
	# 人声：不挖空、不判定，全程播放，保证歌还是"有人唱"
	var voc := Lib.stem_path(sid, "vocals") if sid != "" else ""
	if voc != "":
		var vt: AudioStream = _bus("Clock")._decode(voc)
		if vt != null:
			var vp := AudioStreamPlayer.new()
			vp.bus = "Voice"          # 独立总线：不挂频谱、不参与命中补声，输入再猛也不会跟人声抢
			vp.stream = vt
			add_child(vp)
			_voice = vp
	else:
		# 老分轨没有 vocals：干脆让原曲以正常音量垫底，否则人声彻底消失
		_no_vocals = true
		_bus("Clock").set_bed_volume(-8.0)
	# 采样补声池：打偏/空击/无分轨时轮转播放，连击不会互相切断
	_samples.clear()
	_samples_next = 0
	for _i in GAIN_POOL:
		var s := AudioStreamPlayer.new()
		s.bus = "Inst"
		add_child(s)
		_samples.append(s)


var _beds := {}          # lane -> 挖空版 AudioStream
var _beds_done := true


## 挖空版做好后换到播放器上（开演前调用，播放器还没开始播）
func _apply_beds() -> void:
	if _beds.is_empty():
		return
	for lane in _beds:
		if lane < _lanes.size():
			var p: AudioStreamPlayer = _lanes[lane]
			p.stream = _beds[lane]
			p.volume_db = 0.0


## 给三条分轨各做一份「挖空版」：有标签的时间段样本清零，其它保持原样。
## 有分轨的歌在开场前必需做这一步（约 1–2 秒），做完再开演，保证第 0 秒就是缺口状态。
func _make_beds() -> void:
	_beds.clear()
	_beds_done = true
	if not _stems:
		return
	for lane in 3:
		# 明确拿 wav：Lib.stem_path 会优先返回 ogg（播得快，但没法逐帧挖空）
		var src := Lib.stem_wav_path(str(chart.get("id", "")), LANE_STEM[lane])
		if src == "":
			continue
		var w: AudioStreamWAV = await _cut_bed(src, lanes_sec[lane])
		if w != null:
			_beds[lane] = w
	# 只要有一条轨没能挖空，整体退回「分轨压低」模式，避免一半有缺口一半没有
	if _beds.size() < 3:
		_beds.clear()


## 把 PCM 里所有标签窗口清零，做成 16 位立体声 AudioStreamWAV。
## 窗口 = [t - CUT_BEFORE, t + dur + CUT_AFTER]；tap 的 dur 是 0.25，足够覆盖起音。
## 只对 WAV 源做挖空（ogg/mp3 没法逐帧改样本）。现在的 ogg 分轨旁边都会留一份 .wav（下面那行）：
## tools/separate_song.py 现在会同时留一份 .wav 给挖空用，音频仍然用 ogg 播。
## 一个窗口一个窗口地清零，只写每个样本的低字节和高字节为 0。
func _cut_bed(src: String, events: Array) -> AudioStreamWAV:
	# 读 PCM 可能要在帧间等解码器（ogg 源），所以这个函数是 async，调用处要 await
	var wav := src if src.get_extension() == "wav" else src.get_basename() + ".wav"
	if not FileAccess.file_exists(ProjectSettings.globalize_path(wav)) and not FileAccess.file_exists(wav):
		return null
	var pcm: Dictionary = await SongAnalyze.read_pcm_fast(wav, true, self)
	if pcm.is_empty():
		return null
	var rate: int = pcm["rate"]
	var left: PackedFloat32Array = pcm["left"]
	var right: PackedFloat32Array = pcm["right"]
	var n := left.size()
	var data := PackedByteArray()
	data.resize(n * 4)
	for k in n:
		data.encode_s16(k * 4, int(clampf(left[k], -1.0, 1.0) * 32767.0))
		data.encode_s16(k * 4 + 2, int(clampf(right[k], -1.0, 1.0) * 32767.0))
	for e in events:
		var a := maxi(0, int((float(e["t"]) - CUT_BEFORE) * rate))
		var b := mini(n, int((float(e["t"]) + float(e.get("dur", 0.25)) + CUT_AFTER) * rate))
		if b <= a:
			continue
		# 命中时要补的就是这一段：单独切一份出来，只播它，绝不播整轨
		e["clip"] = _slice_stream(data, rate, a, b)
		for k in range(a, b):
			data[k * 4] = 0
			data[k * 4 + 1] = 0
			data[k * 4 + 2] = 0
			data[k * 4 + 3] = 0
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
	hud.setup(tracks, _played, [])
	add_child(overlay)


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
		# 只有点在分数面板上才忽略；其它任何地方都算打拍（空格键式）
		if ev.pressed and lane < 0 and hud.on_score(ev.position):
			lane = -1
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
	if down:
		_press(source, lane, action)
	else:
		_release(source)


## 按下：只把「真正处于按下」的 source 记进 _held_by_source。
## 之前这里在已有记录时直接 return，一旦有一次松开事件丢失（切窗口等），这个键就永久失效。
## 松开一定清掉记录，所以「按一下没反应、下一按才响」的情况不会再有。
## 按下。action >= 0 表示按的是某个具体动作键，命中必须动作一致；action < 0 为宽松输入（只按时间）。
func _press(source: String, lane: int, action: int = -1) -> void:
	if _held_by_source.has(source):
		# 同一个键连发的重复按下（没有对应的松开）当作一次
		return
	_held_by_source[source] = true
	# 先在时间窗内找「动作也匹配」的最近音符
	var best: Dictionary = {}
	var best_dt := INF
	var best_lane := maxi(lane, 0)
	# 同时记录该轨（动作匹配范围内）最近的音符，用于区分「动作不对」和「没打上」
	var any: Dictionary = {}
	var any_dt := INF
	var any_lane := maxi(lane, 0)
	for l in 3:
		if lane >= 0 and l != lane:
			continue
		for e in lanes_sec[l]:
			if e["judged"] or e["hit"]:
				continue
			var dt: float = absf(float(e["t"]) - t)
			if dt < any_dt:
				any_dt = dt
				any = e
				any_lane = l
			if action >= 0 and int(e.get("sub", 0)) != action:
				continue
			if dt < best_dt:
				best_dt = dt
				best = e
				best_lane = l

	if not best.is_empty() and best_dt <= EARLY + LATE:
		# 命中（动作 + 时机都对）：perfect / good 才把这一段的声音补回来
		best["hit"] = true
		best["judged"] = true
		best["quality"] = "perfect" if best_dt <= PERFECT else "good"
		# 宽松输入（空格/D-F-J/鼠标）不算 perfect，避免蒙对
		if action < 0:
			best["quality"] = "good"
		if best["quality"] == "perfect":
			hits += 1
		# 音频必须在输入这一帧就发出去，否则打击音会晚一帧
		_restore(best_lane, best, str(best["quality"]))
		if str(best["type"]) == "hold":
			_hold[best_lane] = best
		# 画面/HUD/镜头/粒子挪到下一帧（_process 开头执行），减轻输入帧的渲染下发量
		_pending_fx.append(["hit", best_lane, int(best.get("sub", 0)),
			str(best["quality"]), t - float(best["t"]), best_dt <= PERFECT])
		return

	# 没对上：区分「动作按错了」和「时机不对 / 没音符」
	var wrong_action := false
	if action >= 0 and not any.is_empty() and any_dt <= EARLY + LATE:
		# 时间窗里有音符，但动作不是玩家按的那个 → 错击
		wrong_action = true
	# 反馈音用按下的动作音色（让玩家听出自己按的是什么）
	var fb_action := action if action >= 0 else (int(any.get("sub", 0)) if not any.is_empty() else 0)
	_play_sample(maxi(lane, 0) if lane >= 0 else any_lane, fb_action)
	var label := "MISS"
	if wrong_action:
		label = "WRONG"
	elif not any.is_empty() and any_dt > LATE:
		label = "LATE"
	_pending_fx.append(["miss", maxi(lane, 0) if lane >= 0 else any_lane, fb_action, label, wrong_action, false])


## 输入帧里推迟到下一帧执行的画面特效（音频不在这里）
var _pending_fx: Array = []


func _flush_fx() -> void:
	if _pending_fx.is_empty():
		return
	var batch := _pending_fx
	_pending_fx = []
	for it in batch:
		var lane: int = it[1]
		if it[0] == "hit":
			var q: String = it[3]
			_action_fx(lane, it[2], q)
			hud.strike(lane, true, float(it[4]))
			rig.kick(0.08)
			_judge("PERFECT" if q == "perfect" else "GOOD", bool(it[5]))
		else:
			# it[4] = wrong_action：动作按错也算一次失误（断连击 + 橙色 WRONG 提示）
			var wrong: bool = it[4]
			_react(lane, 0.35)
			hud.miss(lane)
			rig.kick(0.03)
			_judge(str(it[3]), false, wrong)


## 判定文字（复用 HUD 的判定位，2 秒后淡出）
var _judge_text := ""
var _judge_until := 0


func _judge(text: String, perfect: bool, wrong := false) -> void:
	_judge_text = text
	_judge_until = Time.get_ticks_msec() + 700
	var g := _g()
	var col = g.get("GOLD") if perfect else g.get("GRAY")
	if wrong:
		col = Color("FF9A3D")     # 动作按错：橙色，和普通灰 MISS 区分开
	hud.set_judge(text, col)


## 不同子轨 = 不同输入动作，命中时给不同的画面/触感反馈：
##   动作 1（重击） 大幅冲击 + 闪光 + 震屏
##   动作 2（普通） 中幅冲击
##   动作 3（轻点） 小幅、只闪一下
func _action_fx(lane: int, action: int, quality: String) -> void:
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
	_react(lane, strength)


func _release(source: String) -> void:
	# 无论这一下有没有命中都清掉，下一次按下一定有效
	_held_by_source.erase(source)


func _notification(what: int) -> void:
	# 切出窗口 / 失焦时松开事件收不到，全部清空，回来还能继续打
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_held_by_source.clear()


func _react(lane: int, strength: float) -> void:
	if stage == null:
		return
	var m = stage.members.get(LANE_ROLE[clampi(lane, 0, 2)])
	if m == null:
		return
	_pick_side *= -1.0
	m.play(lane, strength, _pick_side)
	stage.strike(m, strength)
	if _camera_until < t:
		rig.subject = stage.focus_instrument(LANE_STEM[lane] if lane < 2 else "keys")
		_camera_until = t + 60.0 / _bpm * 3.0


# ---------------------------------------------------------------- holes

## 命中后补回这一段时间里该轨的原声。
## 做法：这条轨的分轨在 t 时刻正在播「挖空」的那一段（即原声的瞬时被暂时压低），
## 这里用同一条分轨的独立播放器，从「事件开始」那一刻开始放，和主线叠在一起，
## 于是缺口被刚好补上；perfect 补得更响，good 稍轻。
## 命中后补回这一小段原声：只播这个音符切出来的 clip（约 0.25–0.3 秒），
## 绝不播放整条分轨；播完立刻停，连按也不会叠出好几条。
func _restore(lane: int, ev: Dictionary, quality: String) -> void:
	var clip: AudioStreamWAV = ev.get("clip", null) as AudioStreamWAV
	if clip != null and lane < _lanes_gain.size():
		var q: AudioStreamPlayer = _free_player(_lanes_gain[lane])
		q.stream = clip
		q.volume_db = -1.0 if quality == "perfect" else -3.5
		q.play(0.0)               # 池里有空闲的就不打断正在响的；clip 自身长度到点自动停
		return
	_play_sample(lane, int(ev.get("sub", 0)))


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
	var sfx := _bus("Sfx")
	if sfx == null or _samples.is_empty():
		return
	# 不同动作给不同音色，打偏/空击也能听出按的是哪个动作
	var name: String = SUB_SAMPLES[clampi(lane, 0, 2)][clampi(action, 0, 2)]
	var stream: AudioStream = sfx.call("sample", name)
	if stream == null:
		stream = sfx.call("sample", SAMPLE_NAMES[clampi(lane, 0, 2)])
	if stream == null:
		return
	var s: AudioStreamPlayer = _free_player(_samples)
	s.stream = stream
	s.volume_db = -8.0
	s.pitch_scale = 1.0
	s.play()
	_g().punch(0.5)
	_g().add_shake(0.1)


# ---------------------------------------------------------------- per-frame

func _process(_dt: float) -> void:
	if not _active:
		return
	# 先用上一帧输入攒下的特效（画面/HUD/镜头），音频已经在输入帧里发过了
	_flush_fx()
	# 用帧内插值的时钟：Clock.t 是每帧采样的整帧值，HUD 每帧只拿到 16ms 的台阶会看得出发抖
	t = float(_bus("Clock").now())
	_expire()
	if _stems and not _started:
		for p: AudioStreamPlayer in _lanes:
			if p.stream is AudioStream and not p.playing:
				p.play(0.0)
		if _voice != null and not _voice.playing:
			_voice.play(0.0)
		_started = true
	_refresh()
	hud.beat = _beat(t)
	_g().set("energy", minf(1.0, float(_judged()) / maxf(1.0, float(total))))
	if _judge_text != "" and Time.get_ticks_msec() > _judge_until:
		_judge_text = ""
		hud.set_judge("", Color.WHITE)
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
	_bus("Clock").set_bed_volume(0.0)
	_bus("Clock").load_builtin()
	_g().set("energy", 0.0)
	rig.live = false
	rig.subject = null
	if stage != null:
		stage.set_performing(false)
	queue_free()


func _finish() -> void:
	var done := 0
	for lane in 3:
		for e in lanes_sec[lane]:
			if e["hit"]:
				done += 1
	close()
	finished.emit(float(done) / maxf(1.0, float(total)), done)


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
