extends Node
const GScript := preload("res://scripts/core/g.gd")
## 歌曲时钟：和铺底音频同步的歌曲时间、拍/小节/段落/视图信号、谱面索引。
## 三种模式：idle（软件时钟，空转节拍）、song（铺底播放）、loop（铺底循环一段小节，标题页用）。

signal beat_hit(beat: int)
signal bar_started(bar: int)
signal section_changed(sec: Dictionary)
signal view_changed(view: String)
signal song_finished
signal loop_wrapped

var song_path := "res://data/song.json"
var bed_path := "res://audio/bed.ogg"

var song: Dictionary = {}
var bpm := 112.0
var beat_len := 60.0 / 112.0
var lead := 4.0
var length := 214.0
var mode := "idle"
var t := 0.0
var beat := 0.0
var bar := 0
var cur_section: Dictionary = {}
var cur_view := "panel"

var bars := 100
var _bed: AudioStreamPlayer
var _by_slot: Dictionary = {}
var _clock := 0.0
var _stamp_us := 0
var _last_pos := -1.0
var _stall := 0.0
var _last_beat := -999
var _last_bar := -999
var _loop := Vector2i(1, 1)
var _done := false
var _movie_mode := false
var song_paused := false


func _ready() -> void:
	process_priority = -90
	_movie_mode = OS.has_feature("movie")
	_bed = AudioStreamPlayer.new()
	_bed.bus = "Bed"
	add_child(_bed)
	reload()


func reload() -> void:
	_reload_from(song_path, bed_path)


func _reload_from(path: String, bed: String) -> void:
	var txt := FileAccess.get_file_as_string(path) if path != "" else ""
	var j: Variant = JSON.parse_string(txt) if txt != "" else null
	song = j if j is Dictionary else {}
	bpm = float(song.get("bpm", 112))
	beat_len = 60.0 / bpm
	lead = float(song.get("lead_beats", 4))
	length = float(song.get("length", 214.0))
	bars = int(song.get("bars", 100))
	_by_slot.clear()
	for e in song.get("events", []):
		(_by_slot.get_or_add(e["slot"], []) as Array).append(e)
	_load_bed(bed)


## 用户导入的歌曲在 user:// 下，不属于 res://，不能走 ResourceLoader；
## 这里按扩展名选解码器，外部歌曲和内置曲目共用同一套播放与时钟。
static func _decode(path: String) -> AudioStream:
	if path.begins_with("res://"):
		return load(path) if ResourceLoader.exists(path) else null
	# user:// 等虚拟路径：FileAccess.file_exists 对它们不可靠，直接按扩展名解码。
	return SongImport.load_audio(path)


func _load_bed(path: String) -> void:
	_bed.stream = _decode(path)


## 切到一首导入歌曲。chart 来自 SongLibrary.load_chart。
func load_external(chart: Dictionary, audio: String, playback: AudioStream = null) -> void:
	song_path = ""
	bed_path = audio
	var built := chart.duplicate(true)
	# 外部谱面用 "lanes"（时间轴上的三轨音符），Clock 现有的段落/事件流程用不上，
	# 但 beat/length/bpm 这些通用字段要保持一致
	_bed.stream = playback if playback != null else _decode(audio)
	song = built
	bpm = float(built.get("bpm", 120.0))
	beat_len = 60.0 / bpm
	lead = float(built.get("beat_zero", 0.0)) / beat_len
	length = float(built.get("length", 0.0))
	bars = maxi(1, int(ceil(length / maxf(0.1, beat_len) / 4.0)))
	_by_slot.clear()


## 回到内置曲目。
func load_builtin() -> void:
	song_path = "res://data/song.json"
	bed_path = "res://audio/bed.ogg"
	reload()


## 外部模式（游玩导入歌曲）可以临时把原曲铺底静音：原曲只作为时钟与「补声」的素材，
## 听不听得到由游玩逻辑决定。空闲/内置曲目会自己恢复。
func set_bed_volume(db: float) -> void:
	_bed.volume_db = db


func has_song() -> bool:
	return not song.is_empty() and _bed.stream != null


func set_bars(n: int) -> void:
	bars = maxi(1, n)


func now() -> float:
	## 输入事件到来时的歌曲秒：帧时间加上帧内已过去的微秒，比整帧时间更准。
	if _movie_mode or song_paused:
		return t
	return t + (Time.get_ticks_usec() - _stamp_us) / 1e6


func beat_to_time(b: float) -> float:
	return (b + lead) * beat_len


func time_to_beat(sec: float) -> float:
	return sec / beat_len - lead


func start_idle() -> void:
	_bed.stop()
	song_paused = false
	_bed.stream_paused = false
	mode = "idle"
	_clock = 0.0
	_reset_edges()


func start_song(from_bar: int = 1) -> void:
	mode = "song"
	_done = false
	_seek(beat_to_time((from_bar - 1) * 4.0 - (lead if from_bar == 1 else 0.0)))
	_reset_edges()


func start_loop(from_bar: int, to_bar: int) -> void:
	mode = "loop"
	_loop = Vector2i(from_bar, to_bar)
	_seek(beat_to_time((from_bar - 1) * 4.0))
	_reset_edges()


func pause_song(at := -1.0) -> void:
	if mode != "song" or song_paused:
		return
	if at >= 0.0:
		_seek(at)
	else:
		t = now()
		_clock = t
		beat = time_to_beat(t)
	song_paused = true
	_bed.stream_paused = true


func resume_song() -> void:
	if not song_paused:
		return
	_stamp_us = Time.get_ticks_usec()
	_last_pos = -1.0
	_stall = 0.0
	song_paused = false
	_bed.stream_paused = false


func stop() -> void:
	_bed.stop()
	start_idle()


func _seek(sec: float) -> void:
	song_paused = false
	_bed.stream_paused = false
	_clock = maxf(sec, 0.0)
	t = _clock
	beat = time_to_beat(t)
	_stamp_us = Time.get_ticks_usec()
	_last_pos = -1.0
	_stall = 0.0
	if _bed.stream != null:
		_bed.play(_clock)


## 用名字找 G 单例：正常运行时是 autoload；无头测试里也是按名字挂上去的节点
func _g():
	return get_node("/root/G")


func _reset_edges() -> void:
	_last_beat = -999
	_last_bar = -999
	cur_section = {}


func _process(dt: float) -> void:
	if song_paused:
		return
	_clock += dt
	# Movie Maker mixes the game's actual audio on the same fixed clock as its frames.
	if mode != "idle" and _bed.playing and not _movie_mode:
		var pos := _bed.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
		_stall = _stall + dt if absf(pos - _last_pos) < 0.00005 else 0.0
		_last_pos = pos
		if _stall < 0.25:
			var synced := lerpf(_clock, pos, 0.5) if absf(_clock - pos) < 0.2 else pos
			_clock = maxf(t, synced)
	t = _clock
	_stamp_us = Time.get_ticks_usec()
	beat = time_to_beat(t)
	if mode == "loop" and beat >= _loop.y * 4.0:
		_seek(beat_to_time((_loop.x - 1) * 4.0))
		t = _clock
		beat = time_to_beat(t)
		_reset_edges()
		loop_wrapped.emit()
	if mode == "song" and t >= length and not _done:
		_done = true
		song_finished.emit()
	_g().beat_phase = beat - floorf(beat)
	_edges()


func _edges() -> void:
	var bi := floori(beat)
	if bi != _last_beat:
		_last_beat = bi
		_g().punch(1.0 if posmod(bi, 4) == 0 else 0.7)
		beat_hit.emit(bi)
	var b := 0 if beat < 0.0 else mini(floori(beat / 4.0) + 1, bars)
	if b != _last_bar:
		_last_bar = b
		bar = b
		if b >= 1:
			bar_started.emit(b)
			var sec := section_at(b)
			if sec != cur_section and not sec.is_empty():
				cur_section = sec
				section_changed.emit(sec)
			var v := view_at(b)
			if v != cur_view:
				cur_view = v
				view_changed.emit(v)


func section_at(b: int) -> Dictionary:
	for s in song.get("sections", []):
		if b >= int(s["start"]) and b < int(s["start"]) + int(s["bars"]):
			return s
	return {}


func view_at(b: int) -> String:
	var v := "panel"
	for e in song.get("views", []):
		if int(e["bar"]) <= b:
			v = e["view"]
	return v


func chord_at(b: int) -> String:
	var c: Array = song.get("chords", [])
	return c[clampi(b - 1, 0, c.size() - 1)] if not c.is_empty() else "Am"


func ladder(chord: String) -> Array:
	return song.get("ladders", {}).get(chord, [57, 59, 60, 62, 64, 65, 67, 69])


func events(slot: String) -> Array:
	return _by_slot.get(slot, [])


func is_safe(b: int) -> bool:
	for r in song.get("safe", []):
		if b >= int(r[0]) and b <= int(r[1]):
			return true
	return false


func slot_active(slot: String, b: int) -> bool:
	var s: Dictionary = song.get("slots", {}).get(slot, {})
	for r in s.get("ranges", []):
		if b >= int(r[0]) and b <= int(r[1]):
			return true
	return false
