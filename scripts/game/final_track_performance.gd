extends Node3D
## The backing has no recorded stems. A tag opens exactly one synchronized audio cell.

signal finished(completeness: float, hits: int)
signal grip_feedback(hand: String, state: String, strength: float)

const SCORE := preload("res://data/final_track.json")
const TAGS := preload("res://data/final_track_tags.json")
const BOARD := preload("res://scripts/ui/final_track_board.gd")
const KEYS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8]
const ROLES := ["", "drummer", "bass", "guitar", "keys", "keys", "drummer", "keys"]
const FOCUS := {"drummer": "drums", "bass": "bass", "guitar": "guitar", "keys": "keys"}
const SEAT_COLORS := {"guitar": 0, "keys": 1, "bass": 2, "drummer": 3}
const EARLY := 0.24
const LATE := 0.13
const TOGETHER := 0.104
const MUTE := -144.0
const NONE := Vector2i(-1, -1)

var playing := false
var clock_time := 0.0
var hits := 0
var last_hit_count := 0
var last_hit_at := -INF
var stage: Stage
var rig: CamRig

var _chart: Dictionary = SCORE.data
var _lanes: Array = TAGS.data.lanes
var _sections: Array = _chart.sections
var _section := -1
var _total := 0
var _mix: AudioStreamSynchronized
var _board: Control
var _held: Dictionary = {}
var _hit: Dictionary = {}
var _cursor := PackedInt32Array()
var _cells: Array[Dictionary] = []


func start(camera: CamRig, venue: Stage) -> bool:
	rig = camera
	stage = venue
	_mix = AudioStreamSynchronized.new()
	_mix.stream_count = 1 + _lanes.size() * 2
	for channel in _mix.stream_count:
		var path := "res://audio/final_track/bed.ogg"
		if channel > 0:
			@warning_ignore("integer_division")
			var lane := (channel - 1) / 2 + 1
			path = "res://audio/final_track/lane_%d_%d.ogg" % [lane, (channel - 1) % 2]
		var clip := load(path) as AudioStream if ResourceLoader.exists(path) else null
		if clip == null:
			return false
		_mix.set_sync_stream(channel, clip)
		_mix.set_sync_stream_volume(channel, 0.0 if channel == 0 else MUTE)
		_cells.append({})
	for lane: Dictionary in _lanes:
		_cursor.append(0)
		_total += lane.tags.size()

	var canvas := CanvasLayer.new()
	canvas.layer = 55
	_board = BOARD.new()
	_board.performance = self
	canvas.add_child(_board)
	add_child(canvas)
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Clock.load_external({"bpm": _chart.bpm, "length": _chart.length, "beat_zero": _chart.beat_zero}, "", _mix)
	Clock.set_bed_volume(0.0)
	Clock.start_song()
	rig.live = true
	rig.set_view("stage")
	stage.set_performing(true)
	_update_section(0.0)
	Input.joy_connection_changed.connect(_pad_connection)
	playing = true
	return true


func cue_count() -> int:
	return _total


func length() -> float:
	return float(_chart.length)


func section_name() -> String:
	return str(_sections[maxi(0, _section)].name)


func lanes() -> Array:
	return _lanes


func was_hit(lane: int, index: int) -> bool:
	return _hit.has(Vector2i(lane, index))


func window_contains(tag: Array, time: float) -> bool:
	var at := float(tag[0])
	var end := float(tag[1])
	return time >= at - EARLY and time <= minf(at + LATE, end - 0.033)


func candidate(lane: int, time: float) -> Vector2i:
	var tags: Array = _lanes[lane].tags
	var closest := NONE
	var distance := INF
	for index in range(_cursor[lane], tags.size()):
		var tag: Array = tags[index]
		var offset := absf(float(tag[0]) - time)
		if float(tag[0]) > time + EARLY:
			break
		if offset < distance and not was_hit(lane, index) and window_contains(tag, time):
			closest = Vector2i(lane, index)
			distance = offset
	return closest


func assisted_targets(time: float) -> Array[Vector2i]:
	var targets: Array[Vector2i] = []
	var nearest := INF
	var anchor := 0.0
	for lane in _lanes.size():
		var id := candidate(lane, time)
		if id == NONE:
			continue
		targets.append(id)
		var at := tag_start(id)
		var distance := absf(at - time)
		if distance < nearest:
			nearest = distance
			anchor = at
	return targets.filter(func(id: Vector2i): return absf(tag_start(id) - anchor) <= TOGETHER)


func tag_start(id: Vector2i) -> float:
	return float(_lanes[id.x].tags[id.y][0])


func is_sustained(tag: Array, lane: int) -> bool:
	return lane in [0, 4, 5, 7] and float(tag[1]) - float(tag[0]) >= 0.62


func play_input(event: InputEvent) -> void:
	if not playing:
		return
	if event is InputEventKey and not event.echo:
		var lane := KEYS.find(event.keycode)
		if event.keycode == KEY_SPACE or lane >= 0:
			_key("key%d" % event.keycode, lane, event.pressed)
	elif event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A:
		_key("pad%d" % event.device, -1, event.pressed)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			_key("mouse", -1, false)
			return
		var hit_area: int = _board.input_at(event.position)
		if hit_area >= -1:
			_key("mouse", hit_area, true)


func feed_grip(event: Dictionary) -> bool:
	if not playing:
		return false
	var hand := str(event.get("hand", ""))
	var source := "grip_" + hand
	match str(event.get("kind", "")):
		"button":
			if hand not in ["left", "right"]:
				return false
			_key(source, -1, bool(event.get("pressed", false)), hand)
		"strike", "cross":
			var zone := int(event.get("zone", -1))
			if hand not in ["left", "right"] or zone < 0 or zone > 3:
				return false
			var lane := zone + (4 if hand == "right" else 0)
			_key(source + "_motion", lane, true, hand, clampf(float(event.get("strength", 0.7)), 0.2, 1.0))
			_held.erase(source + "_motion")
		"lost":
			_release(source)
			_release(source + "_motion")
		_:
			return false
	return true


func _key(source: String, lane: int, down: bool, hand := "", strength := 1.0) -> void:
	if not down:
		_release(source)
		return
	if _held.has(source):
		return
	_held[source] = true
	var time := Clock.now() - G.offset_ms * 0.001
	var targets: Array[Vector2i] = []
	if lane < 0:
		targets = assisted_targets(time)
	else:
		var id := candidate(lane, time)
		if id != NONE:
			targets.append(id)
	if targets.is_empty():
		return
	for id in targets:
		_arm(id, source, hand, strength)
	last_hit_count = targets.size()
	last_hit_at = Clock.now()
	_tick_cells(last_hit_at)


func _arm(id: Vector2i, source: String, hand: String, strength: float) -> void:
	var tag: Array = _lanes[id.x].tags[id.y]
	var channel := 1 + id.x * 2 + id.y % 2
	# The opposite parity can still finish independently while this one is armed.
	if not _cells[channel].is_empty():
		_close(channel)
	_hit[id] = true
	hits += 1
	_cells[channel] = {
		"lane": id.x, "at": float(tag[0]), "end": float(tag[1]), "source": source,
		"hold": is_sustained(tag, id.x) and not source.ends_with("_motion"),
		"hand": hand, "gain": lerpf(0.45, 1.0, strength), "open": false, "shown": false,
	}


func _release(source: String) -> void:
	_held.erase(source)
	for channel in range(1, _cells.size()):
		var cell := _cells[channel]
		if not cell.is_empty() and cell.source == source and cell.hold:
			var cutoff := maxf(Clock.now() + 0.018, float(cell.at) + 0.145)
			cell.end = minf(float(cell.end), cutoff)


func _pad_connection(device: int, connected: bool) -> void:
	if not connected:
		_release("pad%d" % device)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		for source: String in _held.keys():
			_release(source)


func _close(channel: int) -> void:
	_mix.set_sync_stream_volume(channel, MUTE)
	_cells[channel] = {}


func _tick_cells(time: float) -> void:
	# Open only at the final approach. The preceding cell on this parity has
	# already ended, even when two neighboring tags are pressed very early.
	var lookahead := clampf(AudioServer.get_output_latency() + 0.018, 0.022, 0.06)
	for channel in range(1, _cells.size()):
		var cell := _cells[channel]
		if cell.is_empty():
			continue
		if time >= float(cell.end):
			_close(channel)
			continue
		if not cell.open and time >= float(cell.at) - lookahead:
			cell.open = true
			_mix.set_sync_stream_volume(channel, linear_to_db(float(cell.gain)))
		if not cell.shown and time >= float(cell.at):
			cell.shown = true
			_show_hit(cell)


func _show_hit(cell: Dictionary) -> void:
	var lane := int(cell.lane)
	var role: String = ROLES[lane]
	if role != "":
		var verse: Dictionary = _sections[_section]
		if lane == 1 and verse.look == "ink" and stage.look != "ink":
			stage.set_look("ink")
		var member: Performer = stage.members[role]
		var piece := "kick" if lane == 1 else ("hat" if lane == 6 else "")
		var color: Color = G.TRACK_COLORS[SEAT_COLORS[role]]
		var force := float(cell.gain) * 0.72
		member.play(3.0 if lane == 1 else 0.0, force)
		stage.strike(member, force, color, StageVfx.Hit.GOOD, piece, int(SEAT_COLORS[role]))
	if cell.hand != "":
		grip_feedback.emit(str(cell.hand), "confirm", float(cell.gain) * 0.7)


func _update_section(time: float) -> void:
	var next := _section
	while next + 1 < _sections.size() and time >= float(_sections[next + 1].at):
		next += 1
	if next == _section:
		return
	_section = next
	var verse: Dictionary = _sections[_section]
	G.set_palette(str(verse.palette))
	stage.set_look("ribbon" if verse.look == "ink" else str(verse.look))
	rig.subject = stage.focus_instrument(FOCUS[str(verse.role)])


func _process(_dt: float) -> void:
	if not playing:
		return
	clock_time = Clock.now()
	_update_section(clock_time)
	for lane in _lanes.size():
		var tags: Array = _lanes[lane].tags
		var time := clock_time - G.offset_ms * 0.001
		while _cursor[lane] < tags.size() and time > float(tags[_cursor[lane]][0]) + LATE:
			_cursor[lane] += 1
	_tick_cells(clock_time)
	if clock_time >= length():
		playing = false
		finished.emit(float(hits) / maxf(1.0, float(cue_count())), hits)


func close() -> void:
	playing = false
	Clock.stop()
	Clock.set_bed_volume(0.0)
	Clock.load_builtin()
	if rig != null:
		rig.live = false
		rig.subject = null
	if stage != null:
		stage.set_performing(false)
	queue_free()
