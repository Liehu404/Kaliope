class_name DrumPractice
extends Node3D
## Four-bar ensemble rehearsal. Clock owns all beat positions, including replay.
signal leave_requested
const SCORE := preload("res://data/live_score.json")
const CHART := preload("res://data/drum_rehearsal.json")
const Band := preload("res://scripts/game/phrase_band.gd")
const FIRST_BAR := 30
const LAST_BAR := 33
const FIRST_BEAT := (FIRST_BAR - 1) * 4
const END_BEAT := LAST_BAR * 4
const HIT_WINDOW := 0.3
const PAD_KEYS := [KEY_F, KEY_G, KEY_H, KEY_J]
const WARMUP_PADS := {"kit_kick": "F", "kit_snare": "G"}

enum Mode { PLAY, DEMO, REPLAY }

var cue: Dictionary = CHART.data
var band := Band.new()
var warmup: Array[Dictionary] = []
var backing: Array[Dictionary] = []
var mode := Mode.PLAY
var running := false
var prefix := 0
var armed := false
var sounding := false
var struck := 0
var tone := 0.5
var silent_at := 0.0
var choked := false
var _stage: Stage
var _rig: CamRig
var _next_backing := 0
var _press_beats: Array[float] = []
var _warmup_hits := {}
var _held := {}
var _take: Array = []
var _last_take: Array = []
var _playback: Array = []
var _has_take := false
var _next_input := 0
var _controls_from := 0.0

func start(camera: CamRig, venue: Stage) -> void:
	_stage = venue
	_rig = camera
	add_child(band)
	band.note_played.connect(_band_note)
	_build_score()
	%Restart.pressed.connect(_begin.bind(Mode.PLAY))
	%Demo.pressed.connect(_begin.bind(Mode.DEMO))
	%Replay.pressed.connect(_begin.bind(Mode.REPLAY))
	%Leave.pressed.connect(leave_requested.emit)
	%Lanes.pad_pressed.connect(_on_pad_pressed)
	Input.joy_connection_changed.connect(_joy_connection)
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()
	%Lanes.setup(cue, warmup)
	_stage.set_performing(true)
	_stage.show_poster("鼓手排练", "第 30–33 小节", "cn")
	_rig.live = true
	_rig.set_view("stage")
	_rig.subject = _stage.focus_instrument("drums")
	G.set_palette(Clock.section_at(FIRST_BAR).pal)
	_begin(Mode.PLAY)

func _fit_layout() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var ui_scale := minf(viewport_size.x / 1280.0, viewport_size.y / 720.0)
	if ui_scale > 0:
		%Layout.scale = Vector2.ONE * ui_scale
		%Layout.size = viewport_size / ui_scale

func _build_score() -> void:
	for track: Dictionary in SCORE.data.tracks:
		for event: Dictionary in track.events:
			var at := float(event.beat)
			if at < FIRST_BEAT or at >= END_BEAT:
				continue
			if {"track": track.id, "beat": at, "part": event.part} in cue.replace_score_events:
				continue
			var note := {"track": track.id, "beat": at, "part": event.part, "length": event.length}
			if track.id == "drums" and at > FIRST_BEAT and at < cue.prepare_beat and WARMUP_PADS.has(event.part):
				note.pad = WARMUP_PADS[event.part]
				warmup.append(note)
			else:
				backing.append(note)
	backing.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.beat < b.beat)

func _demo_inputs() -> Array:
	var events := []
	for note in warmup:
		events.append([note.pad, note.beat])
	for i in cue.gesture.keyboard.size():
		events.append([cue.gesture.keyboard[i], cue.prepare_beat + 0.25 * (i + 1)])
	return events

func _begin(next_mode: Mode) -> void:
	if next_mode == Mode.REPLAY and not _has_take:
		return
	_stop_voices()
	mode = next_mode
	running = true
	prefix = 0
	armed = false
	sounding = false
	struck = 0
	tone = 0.5
	choked = false
	_controls_from = cue.start_beat + cue.control.open_at
	silent_at = cue.start_beat + cue.control.default_silent_at
	_next_backing = 0
	_next_input = 0
	_press_beats.clear()
	_warmup_hits.clear()
	_take.clear()
	_playback = _demo_inputs() if mode == Mode.DEMO else _last_take.duplicate(true)
	%Cymbal.volume_db = 0.0
	Clock.start_song(FIRST_BAR)
	_refresh(FIRST_BEAT)

func _play_backing(note: Dictionary, late_seconds := 0.0) -> void:
	var duration := float(note.length) * Clock.beat_len
	if late_seconds < duration:
		band.sound(note.part, duration, 0.64, "ensemble", late_seconds)

func _band_note(role: String, lane: float, force: float) -> void:
	if _stage.members.has(role):
		_stage.members[role].play(lane, force, 1.0)

func _action(action: String, beat: float) -> void:
	if action == "Shift":
		if armed and not choked and beat >= _controls_from and beat < silent_at:
			var fade_beats := float(cue.control.release_ms) / (1000.0 * Clock.beat_len)
			silent_at = clampf(beat + fade_beats, cue.start_beat + cue.control.earliest_silent_at, silent_at)
			choked = true
		return
	if beat < cue.prepare_beat:
		for i in warmup.size():
			var note := warmup[i]
			if note.pad == action and not _warmup_hits.has(i) and absf(beat - note.beat) <= HIT_WINDOW:
				_warmup_hits[i] = true
				_play_backing(note)
				break
		return
	if armed or beat >= cue.start_beat - cue.audio_lead_beats:
		return
	var sequence: Array = cue.gesture.keyboard
	if action == "Assist":
		prefix = sequence.size()
		armed = true
		return
	if action != sequence[prefix]:
		prefix = 0
		_press_beats.clear()
		if action != sequence[0]:
			return
	_press_beats.append(beat)
	prefix += 1
	if prefix == sequence.size():
		var first_gap := _press_beats[1] - _press_beats[0]
		var last_gap := _press_beats[-1] - _press_beats[-2]
		var mean_gap := (_press_beats[-1] - _press_beats[0]) / (prefix - 1)
		tone = 0.5 + 0.5 * clampf((first_gap - last_gap) / maxf(mean_gap, 0.001), -1.0, 1.0)
		armed = true

func _live_action(action: String) -> void:
	if not running or mode != Mode.PLAY:
		return
	var seconds := Clock.now()
	if action != "Shift" and seconds >= Clock.beat_to_time(cue.start_beat - cue.audio_lead_beats):
		return
	if action != "Shift":
		seconds -= G.offset_ms * 0.001
	var beat := Clock.time_to_beat(seconds)
	_take.append([action, beat])
	_action(action, beat)

func _on_pad_pressed(index: int) -> void:
	if index == 3 and armed and Clock.beat >= _controls_from:
		_live_action("Shift")
	else:
		_live_action(cue.gesture.keyboard[index])

func _joy_connection(device: int, connected: bool) -> void:
	if not connected:
		_held.erase("joy%d" % device)

func play_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_A:
		var source := "joy%d" % event.device
		if not event.pressed:
			_held.erase(source)
		elif not _held.has(source):
			_held[source] = true
			if not running:
				_begin(Mode.PLAY)
			elif armed and Clock.beat >= _controls_from:
				_live_action("Shift")
			else:
				_live_action("Assist")
		return
	if not event is InputEventKey or event.echo:
		return
	var code: Key = event.keycode
	if not event.pressed:
		_held.erase(code)
		return
	if _held.has(code):
		return
	_held[code] = true
	if code == KEY_R:
		_begin(Mode.PLAY)
		return
	if code == KEY_P:
		_begin(Mode.REPLAY)
		return
	if not running or mode != Mode.PLAY:
		return
	var action := ""
	var index := PAD_KEYS.find(code)
	if index >= 0:
		action = cue.gesture.keyboard[index]
	elif code == KEY_SPACE:
		action = "Assist"
	elif code == KEY_SHIFT:
		action = "Shift"
	else:
		return
	_live_action(action)

func _process(dt: float) -> void:
	if running:
		_advance(Clock.beat, dt)

func _advance(beat: float, dt: float) -> void:
	if beat >= END_BEAT:
		_finish()
		return
	if mode != Mode.PLAY:
		while _next_input < _playback.size() and float(_playback[_next_input][1]) <= beat:
			var input: Array = _playback[_next_input]
			_action(input[0], input[1])
			_next_input += 1
	band.advance(dt)
	while _next_backing < backing.size() and float(backing[_next_backing].beat) <= beat:
		var note := backing[_next_backing]
		_play_backing(note, maxf(0.0, beat - note.beat) * Clock.beat_len)
		_next_backing += 1
	# The stems contain the same short silent lead. Queue them before the first
	# hit so frame rounding doesn't eat the attack of the opening snare.
	var audio_start := float(cue.start_beat) - float(cue.audio_lead_beats)
	if armed and not sounding and beat >= audio_start and beat < cue.end_beat:
		sounding = true
		var offset := (beat - audio_start) * Clock.beat_len
		$Round.volume_db = linear_to_db(maxf(0.0001, 1.0 - tone))
		$Bright.volume_db = linear_to_db(maxf(0.0001, tone))
		$Round.play(offset)
		$Bright.play(offset)
		%Cymbal.play(offset)
	if sounding:
		while struck < cue.events.size() and beat >= cue.start_beat + cue.events[struck].at:
			var hit: Dictionary = cue.events[struck]
			var drummer = _stage.members.drummer
			drummer.play(struck % 4, hit.velocity, -1.0 if struck % 2 == 0 else 1.0)
			_stage.strike(drummer, hit.velocity)
			struck += 1
		if choked and %Cymbal.playing:
			var remaining := maxf(0.0, silent_at - beat) * Clock.beat_len
			var fade_seconds := float(cue.control.release_ms) / 1000.0
			if remaining <= 0:
				%Cymbal.stop()
			elif remaining < fade_seconds:
				%Cymbal.volume_db = linear_to_db(remaining / fade_seconds)
	_refresh(beat)

func _refresh(beat: float) -> void:
	var labels := ["排练", "作者示范", "我的回放"]
	%Position.text = "%s　·　第 %d 小节　/　%d" % [labels[mode], clampi(floori(beat / 4) + 1, FIRST_BAR, LAST_BAR), LAST_BAR]
	var message := "单音到线按键，随后准备 F → G → H → J"
	if beat >= cue.prepare_beat:
		message = "连续按 F → G → H → J，或按空格辅助"
	if armed:
		message = "已接到，听八击过门"
	if beat >= _controls_from and armed:
		message = "听钢琴，按 Shift 或点 J 收镲"
	if choked or (armed and beat >= silent_at):
		message = "镲尾保留 %.2f 拍" % (silent_at - _controls_from)
	if not armed and beat >= cue.start_beat - cue.audio_lead_beats:
		message = "鼓花未接到，听乐队继续"
	if not running:
		message += "　·　R 重练"
	%Status.text = message
	%Lanes.display(beat, prefix, armed, _warmup_hits, silent_at)

func _finish() -> void:
	running = false
	if mode == Mode.PLAY:
		_last_take = _take.duplicate(true)
		_has_take = true
		%Replay.disabled = false
	_stop_voices()
	Clock.start_idle()
	_refresh(END_BEAT)

func _stop_voices() -> void:
	band.stop()
	$Round.stop()
	$Bright.stop()
	%Cymbal.stop()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_held.clear()
		if running and mode == Mode.PLAY and not armed:
			_press_beats.clear()
			prefix = 0
			# Record the same gesture boundary for deterministic replay.
			_take.append(["Reset", Clock.time_to_beat(Clock.now())])

func close() -> void:
	running = false
	_stop_voices()
	Clock.start_idle()
	_rig.live = false
	_rig.subject = null
	_stage.set_performing(false)
	queue_free()
