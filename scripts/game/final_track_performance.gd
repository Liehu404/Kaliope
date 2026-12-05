extends Node3D
## Guided entries wait for a cue from the player. Four-hand play keeps an uninterrupted transport.

signal finished(completeness: float, hits: int)
signal grip_feedback(hand: String, state: String, strength: float)

const SCORE := preload("res://data/final_track.json")
const BOARD := preload("res://scripts/ui/final_track_board.gd")
const KEYS := [KEY_F, KEY_G, KEY_H, KEY_J]
const PAD_KEYS := [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT]
const STEM_ROLES := ["", "drummer", "bass", "guitar", "keys", "keys", "drummer", "keys"]
const FOCUS := {"drummer": "drums", "bass": "bass", "guitar": "guitar", "keys": "keys"}
const SEAT_COLORS := {"guitar": 0, "keys": 1, "bass": 2, "drummer": 3}
const PHRASE_PREP := 1.54
const PHRASE_LOCK := 0.055
const RELAY_PREP := 0.52
const STRIKE_EARLY := 0.15
const STRIKE_LATE := 0.13
const SPAN_LATE := 0.20
const RELAY_TOGETHER := 0.24
const GUIDED_EARLY := 0.56
const GUIDED_LATE := 0.30
const GATE_LEAD := 0.18

var hits := 0
var combo := 0
var clock_time := 0.0
var playing := false
var four_hands := false
var waiting_for_player := false
var current_section := 0
var cue_index := 0
var progress := 0
var prepared := false
var sent := false
var cut_tail := false
var expression := 0.57
var outcome := ""
var outcome_until := 0.0
var stage: Stage
var rig: CamRig

var _chart: Dictionary = SCORE.data
var _sections: Array = _chart.sections
var _cues: Array = _chart.cues.duplicate(true)
var _mix: AudioStreamSynchronized
var _board: Control
var _gains := Vector3.ZERO
var _hit_cues := {}
var _openness := 0.57
var _motion_amount := -1.0
var _motion_until := -INF
var _manual_amount := 0.57
var _span_active := false
var _held := {}
var _relay_times := {}
var _phrase_times: Array[float] = []
var _nudge := 0.0
var _gesture_strength := -1.0
var _last_grip := ""
var _pick_side := 1.0


func start(camera: CamRig, venue: Stage, use_four_hands := false) -> bool:
	rig = camera
	stage = venue
	four_hands = use_four_hands
	for cue: Dictionary in _cues:
		cue["keys"] = (cue["keys"] as Array).map(func(key): return int(key))
	_mix = AudioStreamSynchronized.new()
	_mix.stream_count = 4
	for i in _mix.stream_count:
		var stem: String = ["bed", "natural", "soft", "partner"][i]
		var path := "res://audio/final_track/%s.ogg" % stem
		if not ResourceLoader.exists(path):
			return false
		_mix.set_sync_stream(i, load(path))
		_mix.set_sync_stream_volume(i, 0.0 if i == 0 else -80.0)

	var layer := CanvasLayer.new()
	layer.layer = 55
	_board = BOARD.new()
	_board.performance = self
	layer.add_child(_board)
	add_child(layer)
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	Clock.load_external({"bpm": _chart.bpm, "length": _chart.length, "beat_zero": _chart.beat_zero}, "", _mix)
	Clock.set_bed_volume(0.0)
	Clock.start_song()
	rig.live = true
	rig.set_view("stage")
	stage.set_performing(true)
	current_section = -1
	cue_index = 0
	_update_section(0.0)
	Input.joy_connection_changed.connect(_on_pad_connection)
	playing = true
	return true


func current_cue() -> Dictionary:
	return _cues[cue_index] if cue_index < _cues.size() else {}


func section() -> Dictionary:
	return _sections[maxi(0, current_section)]


func cue_count() -> int:
	return _cues.size()


func score_cues() -> Array:
	return _cues


func cue_was_hit(index: int) -> bool:
	return _hit_cues.has(index)


func length() -> float:
	return float(_chart.length)


func cue_window(cue: Dictionary) -> float:
	if not four_hands:
		return GUIDED_EARLY
	match str(cue.kind):
		"phrase":
			return PHRASE_PREP
		"relay":
			return RELAY_PREP
		_:
			return STRIKE_EARLY


func guided_button_ready() -> bool:
	var cue := current_cue()
	if cue.is_empty() or prepared:
		return false
	var offset := clock_time - G.offset_ms * 0.001 - float(cue.at)
	return waiting_for_player or (offset >= -GUIDED_EARLY and offset <= GUIDED_LATE)


func guided_button_down() -> bool:
	return _held.values().has(-1)


func _is_gate(cue: Dictionary) -> bool:
	return not four_hands and cue.has("gate")


func label_visible() -> bool:
	return clock_time <= outcome_until


func play_input(event: InputEvent) -> void:
	if not playing:
		return
	if event is InputEventKey and not event.echo:
		if four_hands and event.keycode in [KEY_LEFT, KEY_RIGHT]:
			var nudge_key := "left" if event.keycode == KEY_LEFT else "right"
			if event.pressed:
				_held[nudge_key] = -2
			else:
				_held.erase(nudge_key)
			return
		var key := KEYS.find(event.keycode)
		if (four_hands and key >= 0) or event.keycode == KEY_SPACE:
			_command("key%d" % event.keycode, key, event.pressed)
	elif event is InputEventJoypadButton:
		var key := PAD_KEYS.find(event.button_index)
		if (four_hands and key >= 0) or event.button_index == JOY_BUTTON_A:
			_command("pad%d:%d" % [event.device, event.button_index], key, event.pressed)
	elif not four_hands and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed or _board.is_guided_button_at(event.position):
			_command("mouse", -1, event.pressed)
	elif four_hands and event is InputEventJoypadMotion and event.axis == JOY_AXIS_RIGHT_X:
		_nudge = event.axis_value if absf(event.axis_value) > 0.16 else 0.0


## Receives normalized gameplay events after the grip's position/IMU calibration.
func feed_grip(event: Dictionary) -> bool:
	if not playing:
		return false
	var hand := str(event.get("hand", ""))
	var source := "grip_" + hand
	match str(event.get("kind", "")):
		"button":
			if hand not in ["left", "right"]:
				return false
			var key := -1
			if four_hands and not current_cue().is_empty() and current_cue().kind == "relay" and bool(event.get("paired", false)):
				key = 1 if hand == "left" else 2
			_command(source, key, bool(event.get("pressed", false)), -1.0, hand)
		"strike", "cross":
			if hand not in ["left", "right"]:
				return false
			var zone := int(event.get("zone", -1))
			if zone < 0 or zone >= KEYS.size():
				return false
			var strength := clampf(float(event.get("strength", 0.58)), 0.0, 1.0)
			_command(source + "_motion", zone, true, strength, hand)
			_command(source + "_motion", zone, false)
		"span":
			var amount := float(event.get("amount", -1.0))
			if amount < 0.0 or amount > 1.0:
				return false
			var now := Clock.now() - G.offset_ms * 0.001
			_advance(now)
			_motion_amount = amount
			_motion_until = now + 0.25
			var cue := current_cue()
			if not cue.is_empty() and cue.kind == "span" and not prepared and amount >= 0.59:
				if waiting_for_player or (now >= float(cue.at) - cue_window(cue) and now <= float(cue.at) + SPAN_LATE):
					_manual_amount = amount
					_accept(now, "both")
		"lost":
			if hand == "left" or hand == "right":
				_release(source, Clock.now())
				_release(source + "_motion", Clock.now())
			_motion_until = -INF
		_:
			return false
	return true


func _command(source: String, key: int, down: bool, strength := -1.0, hand := "") -> void:
	var now := Clock.now() - G.offset_ms * 0.001
	if not down:
		_release(source, now)
		return
	if _held.has(source):
		return
	_held[source] = key if four_hands else -1
	_advance(now)
	var cue := current_cue()
	if cue.is_empty():
		return
	var at := float(cue.at)
	if not four_hands:
		_guided_input(cue, now, hand, strength)
		return
	if prepared:
		if cue.kind == "phrase" and cue.get("piece", "") == "hat" and key < 0 and now > at + 0.18:
			cut_tail = true
			_feedback("制音", now)
			if hand != "":
				grip_feedback.emit(hand, "confirm", 0.4)
		elif cue.kind == "span" and (key < 0 or cue.keys.has(key)):
			_span_active = true
		return
	if now < at - cue_window(cue):
		return
	if cue.kind == "phrase":
		_phrase_input(cue, now, key, strength, hand)
		return
	var late := SPAN_LATE if cue.kind == "span" else STRIKE_LATE
	if now > at + late:
		return
	if key >= 0 and not cue.keys.has(key):
		_feedback("看亮起的手位", now)
		return
	_gesture_strength = strength
	if cue.kind == "relay" and key >= 0:
		_relay_times[key] = now
		progress = 1
		if not _relay_times.has(1) or not _relay_times.has(2):
			return
		if not _held.values().has(1) or not _held.values().has(2):
			return
		if absf(float(_relay_times[1]) - float(_relay_times[2])) > RELAY_TOGETHER:
			return
		progress = 2
	_span_active = cue.kind == "span"
	_accept(now, "both" if hand != "" and cue.kind == "relay" else hand)


func _guided_input(cue: Dictionary, now: float, hand: String, strength: float) -> void:
	if prepared:
		return
	var offset := now - float(cue.at)
	if not waiting_for_player and (offset < -GUIDED_EARLY or offset > GUIDED_LATE):
		return
	_span_active = cue.kind == "span"
	_openness = 0.73
	_manual_amount = 0.82
	_gesture_strength = strength
	_accept(now, hand)


func _phrase_input(cue: Dictionary, now: float, key: int, strength: float, hand: String) -> void:
	if now > float(cue.at) - PHRASE_LOCK:
		return
	var sequence: Array = cue.keys
	if key < 0:
		progress = sequence.size()
	elif key == int(sequence[progress]):
		_phrase_times.append(now)
		progress += 1
	else:
		progress = 0
		_phrase_times.clear()
		if key == int(sequence[0]):
			_phrase_times.append(now)
			progress = 1
		_feedback("从第一手重新起", now)
	if progress < sequence.size():
		var performer: Performer = stage.members[cue_role(cue)]
		performer.pulse = maxf(performer.pulse, 0.35)
		return
	if _phrase_times.size() >= 3:
		var first := _phrase_times[1] - _phrase_times[0]
		var last := _phrase_times[-1] - _phrase_times[-2]
		_openness = clampf(0.60 + (first - last) * 1.5, 0.16, 0.95)
	else:
		_openness = 0.65
	_gesture_strength = strength
	_accept(now, hand)


func _accept(now: float, hand: String) -> void:
	prepared = true
	_hit_cues[cue_index] = true
	hits += 1
	combo += 1
	_last_grip = hand
	var current := current_cue()
	if current.kind == "relay":
		progress = 2
	_feedback("已接棒" if current.kind == "relay" else ("乐句就绪" if current.kind == "phrase" else "已接住"), now)
	# Open the layer before resuming so the original entrance is audible.
	_apply_mix(now, 0.0, true)
	if waiting_for_player:
		waiting_for_player = false
		Clock.resume_song()
		_feedback("接到了，演出继续", Clock.now())


func cue_role(cue: Dictionary, secondary := false) -> String:
	var stem := int(cue.partner) if secondary else int(cue.stem)
	return STEM_ROLES[stem - 1]


func _release(source: String, now: float) -> void:
	var old: Variant = _held.get(source)
	_held.erase(source)
	var cue := current_cue()
	if old is int and not cue.is_empty() and prepared and cue.kind == "span" and (old < 0 or cue.keys.has(old)):
		_span_active = false
		if now > float(cue.at):
			_feedback("自然收音", now)


func _on_pad_connection(device: int, connected: bool) -> void:
	if connected:
		return
	for source: String in _held.keys():
		if source.begins_with("pad%d:" % device):
			_release(source, Clock.now())
	_nudge = 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		for source: String in _held.keys():
			_release(source, Clock.now())
		_motion_until = -INF
		_nudge = 0.0


func _advance(now: float) -> void:
	var cue := current_cue()
	while not cue.is_empty() and now >= float(cue.at) + float(cue.dur):
		if not prepared and _is_gate(cue):
			return
		if not prepared:
			_feedback("这一句留给乐队", now)
			combo = 0
		cue_index += 1
		prepared = false
		sent = false
		cut_tail = false
		_span_active = false
		expression = 0.57
		_manual_amount = 0.57
		_openness = 0.57
		_gesture_strength = -1.0
		_last_grip = ""
		progress = 0
		_relay_times.clear()
		_phrase_times.clear()
		cue = current_cue()


func _feedback(text: String, now: float) -> void:
	outcome = text
	outcome_until = now + 0.70


func _update_section(now: float) -> void:
	var changed := false
	while current_section + 1 < _sections.size() and now >= float(_sections[current_section + 1].at):
		current_section += 1
		changed = true
	if not changed:
		return
	var verse := section()
	G.set_palette(str(verse.palette))
	stage.set_look(str(verse.look))
	rig.subject = stage.focus_instrument(FOCUS[str(verse.role)])
	if current_section > 0:
		grip_feedback.emit("both", "handoff", 0.45)


func _apply_mix(now: float, dt: float, snap := false) -> void:
	var cue := current_cue()
	var goal := Vector3.ZERO
	if not cue.is_empty() and prepared:
		var at := float(cue.at)
		var p := clampf((now - at) / float(cue.dur), 0.0, 1.0)
		var strength_scale := lerpf(0.72, 1.0, _gesture_strength) if _gesture_strength >= 0.0 else 1.0
		match str(cue.kind):
			"span":
				var axis := float(_held.has("right")) - float(_held.has("left")) + _nudge
				_manual_amount = clampf(_manual_amount + axis * dt * 0.72, 0.08, 1.0)
				var active_motion := now <= _motion_until
				var control := _motion_amount if active_motion else _manual_amount
				expression = lerpf(expression, control, 1.0 - exp(-dt * 17.0)) if not snap else control
				var volume := lerpf(0.24, 1.0, expression) if _span_active or active_motion else 0.16
				goal = Vector3(volume * expression, volume * (1.0 - expression), 0.0)
			"relay":
				var path := smoothstep(0.05, 0.93, p)
				var bias := (_motion_amount - 0.5) * 0.32 if now <= _motion_until else _nudge * 0.16
				expression = clampf(path + bias * sin(PI * p), 0.0, 1.0)
				goal = Vector3(lerpf(1.0, 0.45, expression), 0.0, lerpf(0.47, 1.0, expression))
			"phrase":
				expression = _openness
				goal = Vector3(_openness, 1.0 - _openness, 0.0) * strength_scale * (0.08 if cut_tail else 1.0)
			_:
				expression = strength_scale
				goal.x = strength_scale
				if cue.has("partner"):
					goal.z = strength_scale
	var new_gains := goal if snap else _gains.lerp(goal, 1.0 - exp(-dt * 32.0))
	for channel in 3:
		if goal[channel] == 0.0 and new_gains[channel] < 0.004:
			new_gains[channel] = 0.0
		if absf(new_gains[channel] - _gains[channel]) > 0.002 or (new_gains[channel] == 0.0 and _gains[channel] > 0.0):
			_mix.set_sync_stream_volume(channel + 1, linear_to_db(maxf(0.0001, new_gains[channel])))
	_gains = new_gains


func _show_hit(cue: Dictionary) -> void:
	sent = true
	var role := cue_role(cue)
	var member: Performer = stage.members[role]
	var piece := str(cue.get("piece", ""))
	var force := lerpf(0.58, 0.94, _gesture_strength) if _gesture_strength >= 0.0 else 0.78
	var position_id: int = {"kick": 3, "snare": 2, "hat": 2, "crash": 0}.get(piece, 0)
	_pick_side *= -1.0
	member.play(position_id, force, _pick_side)
	rig.subject = stage.focus_instrument(FOCUS[role])
	var color: Color = G.TRACK_COLORS[SEAT_COLORS[role]]
	stage.strike(member, force, color, StageVfx.Hit.PERFECT, piece, int(SEAT_COLORS[role]),
		ConcertTimbre.UNKNOWN, combo)
	if cue.kind == "strike" and cue.has("partner"):
		var partner := cue_role(cue, true)
		var second: Performer = stage.members[partner]
		var secondary_piece := "kick" if partner == "drummer" else ""
		var secondary_lane := int(SEAT_COLORS[partner])
		second.play(3.0 if partner == "drummer" else 0.0, force * 0.72, _pick_side)
		stage.strike(second, force * 0.72, G.TRACK_COLORS[secondary_lane],
			StageVfx.Hit.GOOD, secondary_piece, secondary_lane, ConcertTimbre.UNKNOWN, combo)
	stage.accent_combo(combo)
	rig.kick(0.10 if role == "drummer" else 0.065)
	if _last_grip != "":
		grip_feedback.emit(_last_grip, "confirm", force)


func _process(dt: float) -> void:
	if not playing or waiting_for_player:
		return
	clock_time = Clock.now()
	_advance(clock_time)
	var cue := current_cue()
	if not prepared and _is_gate(cue) and clock_time >= float(cue.at) - GATE_LEAD:
		var at := float(cue.at)
		# Recover this lead-in on a frame that arrives after the protected beat.
		Clock.pause_song(at - GATE_LEAD if clock_time >= at else -1.0)
		clock_time = Clock.now()
		waiting_for_player = true
		return
	_update_section(clock_time)
	_apply_mix(clock_time, dt)
	if not cue.is_empty() and prepared and not sent and clock_time >= float(cue.at):
		_show_hit(cue)
	if clock_time >= length():
		playing = false
		finished.emit(float(hits) / float(cue_count()), hits)


func close() -> void:
	playing = false
	waiting_for_player = false
	Clock.stop()
	Clock.set_bed_volume(0.0)
	Clock.load_builtin()
	if rig != null:
		rig.live = false
		rig.subject = null
	if stage != null:
		stage.set_performing(false)
	queue_free()
