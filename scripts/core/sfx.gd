extends Node
## 音频：总线、采样缓存、声部池、延后出声。
## 总线：Bed（铺底）→ Master；Inst（乐器）；Thin / Dull 是偏早 / 偏晚时用的滤波总线；Fx 带混响。

const SAMPLE_DIR := "res://audio/samples/"
const POOL := 48

var _cache: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _queue: Array = []
var _loops: Dictionary = {}
var _ghost_budget: Dictionary = {}


func _ready() -> void:
	process_priority = -95
	_make_buses()
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.bus = "Inst"
		add_child(p)
		_pool.append(p)


func _make_buses() -> void:
	for n in ["Bed", "Inst", "Thin", "Dull", "Fx", "Ai", "Melody", "Voice"]:
		if AudioServer.get_bus_index(n) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			AudioServer.set_bus_send(i, "Master")
	# Leave headroom when a printed phrase and its answering line overlap.
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.8
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Master"), limiter)
	var hp := AudioEffectHighPassFilter.new()
	hp.cutoff_hz = 1800.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Thin"), hp)
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = 900.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Dull"), lp)
	var rv := AudioEffectReverb.new()
	rv.room_size = 0.7
	rv.wet = 0.28
	rv.dry = 1.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Fx"), rv)
	var ai_lp := AudioEffectLowPassFilter.new()
	ai_lp.cutoff_hz = 5200.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Ai"), ai_lp)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Bed"), -1.5)
	# Voice 独立给人声：不挂频谱/处理，命中补声和分轨的变动都不会连带它
	var voice := AudioServer.get_bus_index("Voice")
	AudioServer.set_bus_volume_db(voice, 0.0)
	var melody := AudioServer.get_bus_index("Melody")
	var comp := AudioEffectCompressor.new()
	comp.threshold = -13.0
	comp.ratio = 2.0
	comp.attack_us = 12000.0
	comp.release_ms = 120.0
	comp.gain = 0.0
	AudioServer.add_bus_effect(melody, comp)
	AudioServer.set_bus_volume_db(melody, -3.5)


func sample(sname: String) -> AudioStream:
	if _cache.has(sname):
		return _cache[sname]
	var path := SAMPLE_DIR + sname
	var s: AudioStream = null
	for ext in [".ogg", ".wav"]:
		if ResourceLoader.exists(path + ext):
			s = load(path + ext)
			break
	_cache[sname] = s
	return s


func has_sample(sname: String) -> bool:
	return sample(sname) != null


## 立刻播放。cents：音分偏移；bus：Inst / Thin / Dull / Fx / Ai；pan 暂用 AudioStreamPlayer 不支持，改用总线声像见 play_pan。
func play(sname: String, vol_db: float = 0.0, cents: float = 0.0, bus: String = "Inst") -> AudioStreamPlayer:
	var s := sample(sname)
	if s == null:
		return null
	var p := _pool[_next]
	_next = (_next + 1) % POOL
	p.stop()
	p.stream = s
	p.bus = bus
	p.volume_db = vol_db
	p.pitch_scale = pow(2.0, cents / 1200.0)
	p.play()
	return p


## 在歌曲时间 at_sec 出声。早于拍点的动作靠它延后到拍点。
func play_at(at_sec: float, sname: String, vol_db: float = 0.0, cents: float = 0.0, bus: String = "Inst") -> void:
	if at_sec <= Clock.t + 0.004:
		play(sname, vol_db, cents, bus)
		return
	_queue.append([at_sec, sname, vol_db, cents, bus])


func _process(_dt: float) -> void:
	if _queue.is_empty():
		return
	var rest: Array = []
	for q in _queue:
		if Clock.t >= q[0]:
			play(q[1], q[2], q[3], q[4])
		else:
			rest.append(q)
	_queue = rest


func clear_queue() -> void:
	_queue.clear()


## 循环音（手风琴、弓、吹奏）。start_loop 返回一个持续的播放器，用 stop_loop 淡出。
func start_loop(key: String, sname: String, vol_db: float = -6.0, bus: String = "Inst") -> AudioStreamPlayer:
	stop_loop(key, 0.0)
	var s := sample(sname)
	if s == null:
		return null
	if s is AudioStreamWAV:
		var w := (s as AudioStreamWAV).duplicate() as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
		s = w
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = bus
	p.volume_db = vol_db
	add_child(p)
	p.play()
	_loops[key] = p
	return p


func set_loop(key: String, vol_db: float, cents: float = 0.0) -> void:
	var p: AudioStreamPlayer = _loops.get(key)
	if p != null:
		p.volume_db = vol_db
		p.pitch_scale = pow(2.0, cents / 1200.0)


func stop_loop(key: String, fade: float = 0.08) -> void:
	var p: AudioStreamPlayer = _loops.get(key)
	_loops.erase(key)
	if p == null:
		return
	if fade <= 0.0:
		p.queue_free()
		return
	var tw := create_tween()
	tw.tween_property(p, "volume_db", -60.0, fade)
	tw.tween_callback(p.queue_free)


func stop_all_loops() -> void:
	for k in _loops.keys():
		stop_loop(k, 0.05)


## 装饰音配额：每拍最多 2 个。
func ghost_ok(key: String, beat: int) -> bool:
	var rec: Array = _ghost_budget.get(key, [-1, 0])
	if rec[0] != beat:
		rec = [beat, 0]
	if rec[1] >= 2:
		return false
	rec[1] += 1
	_ghost_budget[key] = rec
	return true


func stop_performance() -> void:
	clear_queue()
	stop_all_loops()
	_ghost_budget.clear()
	for p in _pool:
		p.stop()


func lin(v: float) -> float:
	return linear_to_db(clampf(v, 0.0001, 4.0))
