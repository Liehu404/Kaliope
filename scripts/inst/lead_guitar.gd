extends Inst
## Four strings stay in the current chord. One voice per string allows chords, bends and damping.
var voices: Array[AudioStreamPlayer] = []
var levels: Array[float] = []
var ratios: Array[float] = []
var released: Array[bool] = []
var touching := false
var last_string := -1
var origin_y := 0.0
var bend := 0.0
var damped := false
var _direction := 1
var _strum_generation := 0
var _samples := {}


func build() -> void:
	for root in range(48,85,6):
		_samples[root] = load("res://audio/guitar/pick_%d.ogg" % root)
	for i in 4:
		var voice := AudioStreamPlayer.new()
		voice.bus = "Inst"
		add_child(voice)
		voices.append(voice)
		levels.append(-60.0)
		ratios.append(1.0)
		released.append(true)
	# The opening phrase follows the drum cue, then the bass chart supplies the phrasing.
	_evs = []
	for ev in Clock.song["events"]:
		var use_bass: bool = ev["bar"] >= 5 and ev["bar"] <= 99
		if ev["slot"] == ("bass" if use_bass else "drums"):
			_evs.append(ev)
	_idx = 0
	while _idx < _evs.size() and float(_evs[_idx]["beat"]) < maxf(0.0, (Clock.bar-1)*4.0):
		_idx += 1


func target_spec(_ev: Dictionary) -> Dictionary:
	return {"pos":Vector2.ZERO, "radius":0.25}


func _string_at(x: float) -> int:
	return clampi(floori((x - 0.14)/0.72*4.0),0,3)


func contact(pos: Vector2, pressed: bool) -> void:
	touching = pressed
	if pressed:
		origin_y = pos.y
		bend = 0.0
		last_string = _string_at(pos.x)
		pick(last_string, 0.76, 1.0)
	else:
		for i in 4:
			release(i)
		last_string = -1
		bend = 0.0


func slide(pos: Vector2, speed: float) -> void:
	if not touching:
		return
	var lane := _string_at(pos.x)
	bend = clampf((origin_y-pos.y)*6.0,-2.0,2.0)
	game.stage.soloist.held = true
	if lane != last_string:
		var direction := 1 if lane > last_string else -1
		for i in range(last_string+direction,lane+direction,direction):
			pick(i,clampf(0.52+speed*.27,0.55,1.0),direction)
		last_string = lane


func key_string(i: int, down: bool) -> void:
	if down:
		pick(i,0.82,1.0)
	else:
		release(i)


func strum() -> void:
	_strum_generation += 1
	var generation := _strum_generation
	_direction = -_direction
	var direction := _direction
	for i in 4:
		if i > 0:
			await get_tree().create_timer(0.019).timeout
		if retired or generation != _strum_generation:
			return
		pick(i if direction > 0 else 3-i,0.62,direction,i==0)


func end_strum() -> void:
	_strum_generation += 1
	for i in 4:
		release(i)


func pick(i: int, velocity: float, direction: float, judge_note := true) -> void:
	var ladder := Clock.ladder(Clock.chord_at(maxi(1,Clock.bar)))
	var note := int(ladder[[0,2,4,7][i]])
	var root := clampi(48+6*roundi((note-48.0)/6.0),48,84)
	var v := voices[i]
	ratios[i] = pow(2.0,(note-root)/12.0)
	v.stream = _samples[root]
	v.pitch_scale = ratios[i]*pow(2.0,bend/12.0)
	levels[i] = lerpf(-11.5,-5.3,velocity) - (3.0 if damped else 0.0)
	v.volume_db = levels[i]
	released[i] = damped
	v.play()
	game.plucked(i,velocity,direction)
	if judge_note:
		var t := nearest(now_t())
		if t != null:
			resolve(t,now_t(),velocity,"")


func release(i: int) -> void:
	released[i] = true


func step(_now: float, dt: float) -> void:
	for i in voices.size():
		var voice := voices[i]
		if not voice.playing:
			continue
		voice.pitch_scale = ratios[i]*pow(2.0,bend/12.0)
		if released[i] or damped:
			levels[i] = move_toward(levels[i],-65.0,dt*(195.0 if damped else 85.0))
			voice.volume_db = levels[i]
			if levels[i] <= -64.9:
				voice.stop()


func on_retire() -> void:
	for v in voices:
		v.stop()
