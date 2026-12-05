extends SceneTree
## Validates the full four-hand and guided routes, cue gates, and the grip adapter.

const SCORE := preload("res://data/final_track.json")
const GUIDE := preload("res://data/final_track_guide.json")
const KEYS := [KEY_F, KEY_G, KEY_H, KEY_J]

var _failures: Array[String] = []
var _main: Node
var _clock: Node
var _grip_events: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures.append(message)


func _seek(at: float) -> void:
	_clock._bed.stop()
	_clock.t = at
	_clock.beat = _clock.time_to_beat(at)
	if _main.performance != null:
		_main.performance._process(0.016)


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code, true)
	_key(code, false)


func _play_cue(cue: Dictionary, button_only: bool) -> void:
	var at := float(cue.at)
	if button_only:
		_seek(at - (0.37 if cue.kind == "phrase" else 0.08))
		_tap(KEY_SPACE)
	elif cue.kind == "phrase":
		for step in cue.keys.size():
			_seek(at - 0.89 + 0.17 * float(step))
			_tap(KEYS[int(cue.keys[step])])
	elif cue.kind == "relay":
		_seek(at - 0.10)
		_key(KEY_G, true)
		_seek(at - 0.015)
		_key(KEY_H, true)
		_key(KEY_H, false)
		_key(KEY_G, false)
	else:
		_seek(at - 0.06)
		_key(KEYS[int(cue.keys[0])], true)
		_seek(at + 0.01)
		_key(KEYS[int(cue.keys[0])], false)
	_seek(at + 0.02)


func _run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	_main = current_scene
	_clock = root.get_node("Clock")
	_clock._movie_mode = true
	root.get_node("G").offset_ms = 0.0
	_main.concert_grip_feedback.connect(func(hand, state, strength): _grip_events.append(hand + ":" + state))
	var cues: Array = SCORE.data.cues
	for role in ["drummer", "bass", "guitar", "keys"]:
		var notes: Array = GUIDE.data.get(role, [])
		var ordered := notes.duplicate()
		ordered.sort()
		_check(notes.size() > 100 and ordered == notes, "%s needs a timed, sorted real audio guide" % role)
	_main.menu.get_node("FourHands").pressed.emit()
	if _main.performance == null:
		_check(false, "The title button did not open the authored song")
		_done()
		return
	var perf: Node = _main.performance
	_check(absf(_clock.beat_len - 60.0 / 132.5) < 0.00001, "The original song tempo was not applied")
	var mix: AudioStreamSynchronized = _clock._bed.stream
	_check(mix.stream_count == 4, "The real song should use four synchronized streams")
	for channel in mix.stream_count:
		_check(absf(mix.get_sync_stream(channel).get_length() - SCORE.data.length) < 0.04,
			"The four streams should have the exact same transport length")

	for i in cues.size():
		var cue: Dictionary = cues[i]
		if i > 0:
			_check(float(cues[i - 1].at) + float(cues[i - 1].dur) < float(cue.at) - perf.cue_window(cue),
				"Adjacent cues must leave the next preparation window free")
		var before: int = perf.hits
		_play_cue(cue, false)
		_check(perf.hits == before + 1 and perf.sent, "Four-key route lost a cue at %.3f" % float(cue.at))
		if absf(float(cue.at) - 68.614) < 0.001:
			_check(_main.stage.look == "ink", "First ensemble return must enter ink on its authored beat")
	_check(perf.current_section == SCORE.data.sections.size() - 1, "The route skipped the outro")
	_seek(float(SCORE.data.length) + 0.02)
	_check(_main.performance == null and _main.menu.visible, "End of the song should show results")
	_main._title()
	_main.start_button.pressed.emit()
	await process_frame
	perf = _main.performance
	_check(not perf.four_hands, "The primary title button should open the single-button route")
	var gates := 0
	for i in cues.size():
		var cue: Dictionary = cues[i]
		if cue.has("gate"):
			gates += 1
			_check_guided_gate(perf, cue)
		else:
			_play_cue(cue, true)
		_check(perf.hits == i + 1, "Single-button route lost a cue at %.3f" % float(cue.at))
		if cue.kind == "strike" and cue.has("partner"):
			_check(perf._gains.x > 0.7 and perf._gains.z > 0.7,
				"One input should restore both original stems on linked accents")
	_check(gates == 4, "All four key entrances must wait for the player")
	_main._end_play()
	_main._title()

	_main.start_button.pressed.emit()
	_seek(2.51)
	_check(_main.performance.waiting_for_player, "A new run should wait for the first hold again")
	_tap(KEY_ESCAPE)
	_check(_main.performance == null and not _clock.song_paused, "Escape should clear a paused gate and return to title")
	_main.menu.get_node("FourHands").pressed.emit()
	perf = _main.performance
	_seek(2.57)
	_check(_main.feed_grip_event({"kind": "span", "amount": 0.86}), "The grip span event should be accepted")
	_seek(2.68)
	_check(perf.hits == 1 and perf.expression > 0.70, "Grip distance should alter the audible sustain")
	_check(_grip_events.has("both:confirm"), "A sustained cue should report hardware confirmation")
	_seek(2.69)
	_main.feed_grip_event({"kind": "span", "amount": 0.32})
	perf._process(0.10)
	_check(perf.expression < 0.55, "Closing the grips should reduce the sustained layer")
	_seek(12.40)
	for i in 3:
		_seek(12.45 + float(i) * 0.15)
		_main.feed_grip_event({"kind": "cross", "hand": "right", "zone": [0, 1, 3][i], "strength": 0.75})
	_seek(13.20)
	_check(perf.hits == 2 and perf.sent, "Three calibrated crossings should grab the authored intro phrase")
	_seek(209.72)
	_main.feed_grip_event({"kind": "button", "hand": "left", "paired": true, "pressed": true})
	_main.feed_grip_event({"kind": "button", "hand": "left", "paired": true, "pressed": false})
	_main.feed_grip_event({"kind": "button", "hand": "right", "paired": true, "pressed": true})
	_check(perf.hits == 2, "Two taps without overlap should not complete the two-hand relay")
	_main.feed_grip_event({"kind": "button", "hand": "left", "paired": true, "pressed": true})
	_seek(209.94)
	_check(perf.hits == 3 and perf.sent, "Two simultaneously held grips should complete the relay")
	_seek(211.40)
	_check(perf.expression > 0.57, "The incoming real stem should take over during the relay")
	_main.feed_grip_event({"kind": "lost", "hand": "left"})
	_check(not perf._held.has("grip_left"), "A disconnected grip must clear its hold")
	_main._end_play()
	_main._title()
	_check(_clock.song_path == "res://data/song.json", "Closing the new song must restore the old timeline")
	_main._start()
	_check(_main.performance != null and _main.performance.tracks.size() == 10, "Original rehearsal is still playable")
	_main._end_play()
	_done()


func _check_guided_gate(perf: Node, cue: Dictionary) -> void:
	var at := float(cue.at)
	_seek(at - 0.10)
	var waiting_at: float = _clock.now()
	_check(perf.waiting_for_player and _clock.song_paused, "Song should wait before %.3f" % at)
	_clock._process(0.5)
	perf._process(0.5)
	_check(is_equal_approx(_clock.now(), waiting_at), "Waiting must freeze the song and the stage clock")
	var previous: int = perf.hits
	_tap(KEY_F)
	_check(perf.waiting_for_player and perf.hits == previous, "Guide mode should keep waiting for the visible control")
	var use_mouse := at > 10.0 and at < 20.0
	if use_mouse:
		var board: Control = perf._board
		var unit: float = board._layout_scale()
		_click(Vector2(5.0, 5.0), true)
		_check(perf.waiting_for_player, "Clicking the stage should not skip a gate")
		var pad_position: Vector2 = board.get_global_transform_with_canvas() * (
			board._layout_origin(unit) + board.PAD.get_center() * unit)
		_check(board.is_guided_button_at(pad_position), "The visible Space pad should receive a viewport-space click")
		_click(pad_position, true)
	else:
		_key(KEY_SPACE, true)
	_check(not perf.waiting_for_player and not _clock.song_paused, "The guided button should resume the transport")
	_clock._process(0.015)
	_check(_clock.now() > waiting_at, "Audio transport must advance after resuming")
	_seek(at + 0.01)
	if cue.kind == "span":
		var held_gain: float = perf._gains.x
		_key(KEY_SPACE, false)
		perf._process(0.15)
		_check(perf._gains.x < held_gain * 0.4, "Releasing Space should clearly lower the long note")
	elif use_mouse:
		_click(Vector2(5.0, 5.0), false)
	else:
		_key(KEY_SPACE, false)


func _click(position: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = position
	event.pressed = down
	# Main receives mouse positions after the engine applies viewport stretch.
	_main._input(event)


func _done() -> void:
	_main.queue_free()
	for i in 25:
		OS.delay_msec(4)
		await process_frame
	print("Final track: ", SCORE.data.cues.size(), " cues | ", _failures)
	quit(0 if _failures.is_empty() else 1)
