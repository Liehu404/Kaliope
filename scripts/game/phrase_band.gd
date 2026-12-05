extends Node
## Each live gesture owns its voice and release envelope.
signal note_played(role: String, lane: float, force: float)
const VOICES := preload("res://data/live_voices.json")

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var active := {}
var _sequence := 0

func _ready() -> void:
	for part: String in VOICES.data:
		_streams[part] = load("res://audio/live/%s.ogg" % part)
	for i in 40:
		var p := AudioStreamPlayer.new()
		p.bus = &"Melody"
		add_child(p)
		_players.append(p)

func sound(part: String, duration: float, strength: float, source: String, offset := 0.0) -> int:
	var spec: Dictionary = VOICES.data[part]
	for p in _players:
		if p.has_meta(&"voice_id"):
			continue
		_sequence += 1
		var gain := float(spec.gain) + linear_to_db(clampf(strength,.2,1))
		var end := clampf(duration,float(spec.min),float(spec.max))
		p.stream = _streams[part]
		p.volume_db = gain
		p.pitch_scale = 1.0
		p.set_meta(&"voice_id",_sequence)
		p.play(maxf(0,offset))
		active[_sequence] = {"p":p,"spec":spec,"part":part,"age":offset,"end":end,
			"gain":gain,"source":source,"note":0,"bend":0.0,
			"melodic":spec.bend}
		return _sequence
	return -1

func bend(id: int, amount: float) -> void:
	if active.has(id) and active[id].melodic:
		active[id].bend = clampf(amount,-1,1)

func release(id: int) -> void:
	if active.has(id):
		var v: Dictionary = active[id]
		v.end = minf(v.end, maxf(v.age,v.spec.min))
		v.bend = 0.0

func end_replays() -> void:
	for id in active:
		if active[id].source == "loop":
			release(id)

func advance(dt: float) -> void:
	for id in active.keys():
		var v: Dictionary = active[id]
		var p: AudioStreamPlayer = v.p
		var notes: Array = v.spec.motion
		while v.note < notes.size() and float(notes[v.note][0]) <= float(v.age):
			var event: Array = notes[v.note]
			note_played.emit(event[1],event[2],event[3])
			v.note += 1
		# The written attacks keep their tuning. Only the sustained final
		# note responds to a small bend, with a smooth return on release.
		if v.melodic and v.note == notes.size():
			var target := pow(2.0, float(v.bend)*.35/12)
			p.pitch_scale = lerpf(p.pitch_scale,target,1.0-exp(-dt*19))
		var after := float(v.age)-float(v.end)
		if after > .19 or not p.playing:
			p.stop()
			p.remove_meta(&"voice_id")
			active.erase(id)
		elif after > 0:
			p.volume_db = float(v.gain) - 42 * after / .19
		v.age += dt

func pause_voices(paused: bool) -> void:
	for p in _players:
		p.stream_paused = paused

func stop() -> void:
	for p in _players:
		p.stop()
		if p.has_meta(&"voice_id"):
			p.remove_meta(&"voice_id")
	active.clear()
