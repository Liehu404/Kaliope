extends SceneTree
## Ensures silent input never enables recorded material, including voice.

const DATA := preload("res://data/final_track_tags.json")
const MUTE := -144.0
var failures: Array[String] = []
var main: Node
var clock: Node


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)


func run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	main = current_scene
	clock = root.get_node("Clock")
	clock._movie_mode = true
	root.get_node("G").offset_ms = 0
	var lanes: Array = DATA.data.lanes
	check(lanes.size() == 8, "The eight source tracks must each have their own playable lane")
	var total := 0
	for lane: Dictionary in lanes:
		var last_end := -1.0
		check(not lane.tags.is_empty(), "Every source lane should have playable audio")
		for tag: Array in lane.tags:
			check(float(tag[0]) >= last_end and float(tag[1]) > float(tag[0]), "Recorded cells need ordered, disjoint time windows")
			last_end = float(tag[1])
		total += lane.tags.size()
	check(lanes[0].label == "人声" and lanes[0].tags.size() > 600, "Vocals must be split into independently playable cells")

	main.start_button.pressed.emit()
	var perf: Node = main.performance
	if perf == null:
		check(false, "The title button did not start the track")
		finish()
		return
	var mix := clock._bed.stream as AudioStreamSynchronized
	check(mix != null and mix.stream_count == 17, "The bed and eight pairs of streams must share the transport")
	check(perf.cue_count() == total, "Scoring must include all playable lanes")
	for channel in mix.stream_count:
		check(absf(mix.get_sync_stream(channel).get_length() - perf.length()) < 0.05,
			"Every stream must have the correct timebase")
	for time: float in [3.1, 18.2, 68.7, 152.0, 209.95, 340.0]:
		advance(perf, time)
		check(open_channels(mix).is_empty() and perf.hits == 0, "An idle run must only emit the synthesized bed")
	check(main.stage.look != "ink", "The backing should not trigger a drum-led ink cue by itself")

	main._end_play()
	main._title()
	main.start_button.pressed.emit()
	perf = main.performance
	mix = clock._bed.stream as AudioStreamSynchronized
	var voice: Array = lanes[0].tags[0]
	var at := float(voice[0])
	advance(perf, at - 0.12)
	tap(KEY_1)
	check(open_channels(mix).is_empty(), "An early input should wait for its own audio cell")
	advance(perf, at + 0.016)
	check(perf.was_hit(0, 0) and open_channels(mix) == [1], "Key 1 must unlock just the first vocal tag")
	advance(perf, float(voice[1]) + 0.018)
	check(open_channels(mix).is_empty(), "Ending the vocal cell must mute its slot")
	advance(perf, float(lanes[0].tags[1][0]) + 0.02)
	check(open_channels(mix).is_empty(), "A subsequent unplayed word must remain silent")

	var bundle_time := 0.0
	var expected: Array[Vector2i] = []
	for tag: Array in lanes[1].tags:
		var t := float(tag[0])
		if t < 23.0:
			continue
		advance(perf, t)
		expected = perf.assisted_targets(t)
		if expected.size() >= 3:
			bundle_time = t
			break
	check(not expected.is_empty(), "The real chart must have timing bundles for Space")
	if not expected.is_empty():
		var previous: int = perf.hits
		key(KEY_SPACE, true)
		advance(perf, bundle_time + 0.11)
		var channels := open_channels(mix)
		var wanted: Array[int] = []
		for id in expected:
			wanted.append(1 + id.x * 2 + id.y % 2)
			check(perf.was_hit(id.x, id.y), "Space must activate every note in its own timing bundle")
		check(channels.all(func(channel): return channel in wanted) and perf.hits == previous + expected.size(),
			"Space should never open unrelated source tracks")
		key(KEY_SPACE, false)

	var held: Array = []
	for tag: Array in lanes[5].tags:
		if float(tag[0]) > bundle_time + 1.0 and perf.is_sustained(tag, 5):
			held = tag
			break
	check(not held.is_empty(), "The sustained audio lane should offer hold tags")
	if not held.is_empty():
		advance(perf, float(held[0]) + 0.01)
		key(KEY_6, true)
		check(open_channels(mix).size() == 1, "A held single-track key should open just that note")
		key(KEY_6, false)
		advance(perf, float(held[0]) + 0.19)
		check(open_channels(mix).is_empty(), "Early release should shorten the recorded long tag")
	advance(perf, perf.length() + 0.01)
	check(main.performance == null and main.menu.visible, "Finishing should return to the results view")
	check(clock.song_path == "res://data/song.json", "The built-in rehearsal clock must be restored")
	finish()


func open_channels(mix: AudioStreamSynchronized) -> Array[int]:
	var channels: Array[int] = []
	for channel in range(1, mix.stream_count):
		if mix.get_sync_stream_volume(channel) > MUTE:
			channels.append(channel)
	return channels


func advance(perf: Node, time: float) -> void:
	clock._bed.stop()
	clock.t = time
	clock.beat = clock.time_to_beat(time)
	perf._process(0.016)


func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(code: Key) -> void:
	key(code, true)
	key(code, false)


func finish() -> void:
	main.queue_free()
	for i in 25:
		OS.delay_msec(4)
		await process_frame
	print("Strict stem gating: ", failures)
	quit(0 if failures.is_empty() else 1)
