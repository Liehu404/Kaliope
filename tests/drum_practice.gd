extends SceneTree
## Headless integration regression against the design's musical reference cases.
var failures: Array[String] = []
var clock: Node

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)

func set_beat(beat: float) -> void:
	clock.beat = beat
	clock.t = clock.beat_to_time(beat)
	clock._stamp_us = Time.get_ticks_usec()

func key(code: int, down: bool, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func tap(code: int) -> void:
	key(code, true)
	key(code, true, true)
	key(code, false)

func run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var main = current_scene
	clock = root.get_node("Clock")
	var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://docs/examples/grip-drum-fill.v1.json"))
	main.actions_layer.get_node("Actions/DrumRehearsal").pressed.emit()
	var practice = main.performance
	check(practice != null, "Title action did not open rehearsal")
	if practice == null:
		quit(1)
		return
	var codes := {"F": KEY_F, "G": KEY_G, "H": KEY_H, "J": KEY_J, "Shift": KEY_SHIFT}
	for event in practice.cue.replace_score_events:
		check(not _contains(practice.backing, event), "Old drum fill still scheduled")
	for event in fixture.unchanged_reference_events:
		check(_contains(practice.backing, event), "Lost an unassigned event: " + str(event))
	for fps in [30, 60, 120]:
		for reference in fixture.reference_cases:
			if reference.owner == "auto":
				practice.get_node("%Demo").pressed.emit()
			else:
				tap(KEY_R)
			var index := 0
			var delta := 1.0 / float(fps)
			var previous_beat := 116.0
			for frame in ceili(16.0 * float(clock.beat_len) * fps) + 1:
				var beat := minf(132.0, 116.0 + frame * delta / float(clock.beat_len))
				while index < reference.input.size() and float(reference.input[index][1]) <= beat:
					var input: Array = reference.input[index]
					set_beat(float(input[1]))
					tap(codes[input[0]])
					index += 1
				set_beat(beat)
				practice._advance(beat, delta)
				if previous_beat < 122.0 and beat >= 122.0 and reference.expected_attacks > 0:
					check(practice.get_node("Round").playing and practice.get_node("Cymbal").playing, "Stems did not start together")
				previous_beat = beat
			check(practice.struck == int(reference.expected_attacks), str(reference["case"]) + ": wrong attack count")
			if reference.has("silent_by_beat"):
				check(absf(practice.silent_at - reference.silent_by_beat) < 0.01, "Wrong cymbal cutoff")
			check(not practice.running and practice.band.active.is_empty(), "Voices survived ending")
	var saved_tail: float = practice.silent_at
	tap(KEY_P)
	practice._advance(122.1, 0.01)
	practice._advance(125.1, 0.01)
	check(practice.struck == 8 and absf(saved_tail - practice.silent_at) < 0.001, "Replay changed the fill or its choke")
	tap(KEY_R)
	set_beat(117.0)
	tap(KEY_G)
	check(practice._warmup_hits.size() == 1, "Four-lane warmup missed a snare")
	set_beat(120.2)
	tap(KEY_G)
	check(practice.prefix == 0, "Wrong pad advanced gesture")
	tap(KEY_F)
	tap(KEY_H)
	check(practice.prefix == 0, "Wrong prefix failed to reset")
	tap(KEY_SPACE)
	check(practice.armed and practice.prefix == 4, "Assist did not arm the fill")
	set_beat(123.8)
	key(KEY_SHIFT, true)
	set_beat(124.5)
	key(KEY_SHIFT, true, true)
	check(not practice.choked, "Held key from before the cymbal choked it")
	key(KEY_SHIFT, false)
	tap(KEY_SHIFT)
	check(practice.choked, "Fresh choke ignored")
	tap(KEY_R)
	for i in 4:
		set_beat(120.3 + 0.3 * i)
		practice.get_node("%Lanes").pad_pressed.emit(i)
	check(practice.armed, "Pointer route failed to arm the fill")
	set_beat(124.5)
	practice.get_node("%Lanes").pad_pressed.emit(3)
	check(practice.choked, "Pointer choke ignored")
	tap(KEY_R)
	set_beat(120.5)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	practice.play_input(pad)
	set_beat(124.5)
	practice.play_input(pad)
	check(practice.armed and not practice.choked, "Held gamepad A double-triggered")
	pad.pressed = false
	practice.play_input(pad)
	pad.pressed = true
	practice.play_input(pad)
	check(practice.choked, "Second gamepad A did not choke")
	tap(KEY_R)
	set_beat(121.99)
	tap(KEY_SPACE)
	check(not practice.armed, "Late input bypassed the audio scheduling deadline")
	tap(KEY_ESCAPE)
	check(main.performance == null and main.menu.visible and clock.mode == "idle", "Escape did not restore title")
	main.queue_free()
	await process_frame
	print("Drum rehearsal: ", failures)
	quit(0 if failures.is_empty() else 1)

func _contains(notes: Array, event: Dictionary) -> bool:
	for note in notes:
		if note.track == event.track and note.beat == event.beat and note.part == event.part:
			return true
	return false
