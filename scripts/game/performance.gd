extends Node3D
signal finished(completeness: float, hits: int)

const LiveScore := preload("res://scenes/ui/live_score.tscn")
const Band := preload("res://scripts/game/phrase_band.gd")
const SCORE := preload("res://data/live_score.json")
const EARLY := .24
const LATE := .30
const PlayKeys := preload("res://scripts/core/play_keys.gd")
const LANE_KEYS := PlayKeys.LANE_KEYS
var tracks: Array = SCORE.data.tracks
var guide: Array = SCORE.data.guide
var band := Band.new()
var hud: Hud
var rig: CamRig
var stage: Stage
var hits := 0
var guide_hits := {}
var cursors := PackedInt32Array()
var played: Array[Dictionary] = []
var guide_cursor := 0
var _indices := {}
var _guide_beats := {}
var _held := {}
var _pad_lane := {}
var _active := false
var _camera_until := -1.0
var _pick_side := 1.0
var _mouse_origin := 0.0

func start(camera: CamRig, venue: Stage) -> void:
	rig = camera
	stage = venue
	cursors.resize(tracks.size())
	for i in tracks.size():
		_indices[tracks[i].id] = i
		played.append({})
	for point: Array in guide:
		_guide_beats[float(point[0])] = true
	add_child(band)
	band.note_played.connect(_note)
	var overlay := LiveScore.instantiate()
	hud = overlay.get_node("Hud")
	hud.setup(tracks, played, SCORE.data.bed)
	add_child(overlay)
	Clock.section_changed.connect(_section)
	Clock.song_finished.connect(_finish)
	Input.joy_connection_changed.connect(_joy_connection)
	stage.set_performing(true)
	rig.live = true
	rig.set_view("stage")
	rig.subject = stage.focus_instrument("guitar")
	_active = true
	Clock.start_song()
	_section(Clock.section_at(1))
	_refresh()

func _section(section: Dictionary) -> void:
	if _active:
		hud.section_name = section.name
		G.set_palette(section.pal)
		stage.accent_section()

func _beat(now: float) -> float:
	return Clock.time_to_beat(now - G.offset_ms*.001)

func _expire(beat: float) -> void:
	var cutoff := beat-LATE/Clock.beat_len
	for i in tracks.size():
		var events: Array = tracks[i].events
		while cursors[i]<events.size() and float(events[cursors[i]].beat)<cutoff:
			cursors[i] += 1
	while guide_cursor<guide.size() and float(guide[guide_cursor][0])<cutoff:
		if not guide_hits.has(float(guide[guide_cursor][0])):
			hud.miss(int(_indices[guide[guide_cursor][1]]))
		guide_cursor += 1

func guide_index(beat: float) -> int:
	# Prefer the closest unplayed accent while adjacent hit windows overlap.
	var nearest := -1
	var distance := INF
	for i in range(guide_cursor,guide.size()):
		var at := float(guide[i][0])
		if guide_hits.has(at):
			continue
		if at>beat+EARLY/Clock.beat_len:
			return i if nearest<0 else nearest
		if absf(at-beat)<distance:
			nearest = i
			distance = absf(at-beat)
	return nearest

func _target(lane: int, beat: float) -> int:
	var events: Array = tracks[lane].events
	var nearest := -1
	var distance := INF
	for i in range(cursors[lane],events.size()):
		var delta := (float(events[i].beat)-beat)*Clock.beat_len
		if delta>EARLY:
			break
		if delta >= -LATE and absf(delta)<distance:
			nearest = i
			distance = absf(delta)
	return nearest

func _press(source: String, lane: int) -> void:
	if _held.has(source):
		return
	var now := Clock.now()
	var beat := _beat(now)
	_expire(beat)
	if lane<0:
		var next := guide_index(beat)
		lane = int(_indices[guide[next][1]]) if next>=0 else 0
	var track: Dictionary = tracks[lane]
	var ix := _target(lane,beat)
	var chord := Clock.chord_at(clampi(floori(Clock.time_to_beat(now)/4)+1,1,int(Clock.song.bars)))
	var part: String = track.free[chord]
	var duration := clampf((4-fposmod(Clock.time_to_beat(now),4))*Clock.beat_len,.20,2.28)
	var strength := .81
	var new_hit := ix>=0 and not played[lane].has(ix)
	var offset := 0.0
	if ix>=0:
		var event: Dictionary = track.events[ix]
		offset = (beat-float(event.beat))*Clock.beat_len
		part = event.part
		duration = maxf(.15,float(event.length)*Clock.beat_len)
		strength = lerpf(1.0,.84,clampf(absf(float(event.beat)-beat)*Clock.beat_len/LATE,0,1))
		if new_hit:
			played[lane][ix] = true
			hits += 1
			if _guide_beats.has(float(event.beat)):
				guide_hits[float(event.beat)] = true
	var voice := band.sound(part,duration,strength,source)
	_held[source] = {"lane":lane,"voice":voice}
	hud.strike(lane,new_hit,offset)
	var member = stage.focus_instrument(track.id)
	var hit := StageVfx.Hit.FREE
	if new_hit:
		hit = StageVfx.Hit.PERFECT if absf(offset) < Hud.PERFECT_WINDOW else StageVfx.Hit.GOOD
	var drum_piece := "hat" if track.id == "shaker" else part.trim_prefix("kit_")
	stage.strike(member, strength, hud.colors[lane], hit, drum_piece, lane, ConcertTimbre.sample(part), hud.combo)
	if new_hit:
		stage.accent_combo(hud.combo)
	if now>=_camera_until:
		rig.subject = member
		_camera_until = now+Clock.beat_len*3
	rig.kick(.09 if ix>=0 else .04)
	_refresh()

func _release(source: String) -> void:
	if _held.has(source):
		band.release(_held[source].voice)
		_held.erase(source)

func play_input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventMouseMotion and _held.has("mouse"):
		band.bend(_held.mouse.voice,(_mouse_origin-event.position.y)/(get_viewport().get_visible_rect().size.y*.15))
		return
	var source := ""
	var lane := -1
	var down := false
	if event is InputEventKey:
		if event.echo:
			return
		lane = PlayKeys.builtin_lane(event.keycode)
		if lane<0 and event.keycode!=PlayKeys.STRIKE:
			return
		source = "key%d" % event.keycode
		down = event.pressed
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		source = "mouse"
		lane = hud.lane_at(event.position)
		if event.pressed and lane<0 and hud.on_score(event.position):
			return
		if event.pressed:
			_mouse_origin = event.position.y
		down = event.pressed
	elif event is InputEventJoypadMotion:
		source = "pad%d" % event.device
		if event.axis==JOY_AXIS_LEFT_Y and _held.has(source):
			band.bend(_held[source].voice,-event.axis_value)
		return
	elif event is InputEventJoypadButton:
		source = "pad%d" % event.device
		if event.button_index in [JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_DOWN] and event.pressed:
			var step := 1 if event.button_index==JOY_BUTTON_DPAD_DOWN else -1
			lane = posmod(int(_pad_lane.get(source,-1))+1+step,tracks.size()+1)-1
			_pad_lane[source] = lane
			hud.select_pad(event.device,lane)
			return
		if event.button_index!=JOY_BUTTON_A:
			return
		lane = _pad_lane.get(source,-1)
		down = event.pressed
	else:
		return
	if down:
		_press(source,lane)
	else:
		_release(source)

func _note(role: String, lane: float, force: float) -> void:
	_pick_side *= -1
	stage.members[role].play(lane,force,_pick_side)

func _joy_connection(device: int, connected: bool) -> void:
	if not connected:
		var source := "pad%d" % device
		_release(source)
		_pad_lane.erase(source)
		hud.select_pad(device,-1)

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and _active:
		for source in _held.keys():
			_release(source)

func _refresh() -> void:
	var beat := _beat(Clock.t)
	var point := guide_index(beat)
	hud.beat = beat
	hud.guide_lane = int(_indices[guide[point][1]]) if point>=0 else -1
	hud.guide_beat = float(guide[point][0]) if point>=0 else INF
	hud.hits = hits
	hud.bar = maxi(1,Clock.bar)
	hud.starts = cursors
	hud.held_lanes.clear()
	for gesture: Dictionary in _held.values():
		if band.active.has(gesture.voice):
			var v: Dictionary = band.active[gesture.voice]
			if v.age<v.end:
				hud.held_lanes[gesture.lane] = true

func _process(dt: float) -> void:
	if not _active:
		return
	_expire(_beat(Clock.t))
	band.advance(dt)
	_refresh()
	G.energy = minf(1,float(guide_hits.size())/maxi(1,guide_cursor+1))

func _finish() -> void:
	if _active:
		finished.emit(float(guide_hits.size())/guide.size(),hits)

func close() -> void:
	_active = false
	band.stop()
	Clock.start_idle()
	G.energy = 0
	rig.live = false
	rig.subject = null
	stage.set_performing(false)
	queue_free()
