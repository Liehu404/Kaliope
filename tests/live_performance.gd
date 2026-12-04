extends SceneTree
## Godot --headless --fixed-fps 30 --script res://tests/live_performance.gd
var failures: Array[String] = []
var final_hits := -1
var quality := -1.0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message):
		failures.append(message)

func key(code: Key, down: bool, repeat := false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = down
	e.echo = repeat
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func on_finish(q: float,hits: int) -> void:
	quality = q
	final_hits = hits

func run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var main = current_scene
	var clock = root.get_node("Clock")
	var venue := [main.stage.get_instance_id(),main.rig.cam.get_instance_id()]
	for mode in ["silent","guide","ensemble"]:
		main._start()
		var p = main.performance
		p.finished.connect(on_finish)
		final_hits = -1
		var guide_size: int = p.guide.size()
		var expected := 0
		var count := PackedInt32Array()
		var sections := {}
		var last_beat := -INF
		var all_together := false
		count.resize(p.tracks.size())
		for tr in p.tracks:
			expected += tr.events.size()
		check(p.tracks.size()==10 and p.hud.held_lanes.is_empty(),"Incomplete or dirty track sheet")
		for frame in 7100:
			if main.performance==null:
				break
			# The full-chart run uses fixed frame time. Real-time desktop tests
			# separately exercise the original backing audio and the master mix.
			clock._bed.stop()
			check(clock.mode=="song" and clock.beat>=last_beat,"Transport waited or moved backwards")
			last_beat = clock.beat
			sections[p.hud.section_name] = true
			if mode=="guide":
				var index: int = p.guide_index(clock.beat)
				if index>=0 and clock.beat>=float(p.guide[index][0]):
					key(KEY_SPACE,true)
					key(KEY_SPACE,true,true)
					key(KEY_SPACE,false)
			elif mode=="ensemble":
				var fired := []
				for i in p.tracks.size():
					var notes: Array = p.tracks[i].events
					if count[i]<notes.size() and clock.beat>=notes[count[i]].beat:
						key(p.LANE_KEYS[i],true)
						fired.append(i)
						count[i] += 1
				if fired.size()==10:
					all_together = true
					check(p._held.size()==10,"Simultaneous keys interfered")
				for lane in fired:
					key(p.LANE_KEYS[lane],false)
			else:
				check(p.band.active.is_empty(),"Unplayed score emitted a voice")
			await process_frame
		check(main.performance==null and sections.size()==9,"Failed to reach the ending in "+str(mode))
		if mode=="silent":
			check(final_hits==0 and quality==0,"Hands-off run got credit")
		elif mode=="guide":
			check(final_hits==guide_size and is_equal_approx(quality,1),"Single-button route lost an accent")
		else:
			check(final_hits==expected and is_equal_approx(quality,1) and all_together,"Ensemble missed a charted note or simultaneous entry")
		check(venue==[main.stage.get_instance_id(),main.rig.cam.get_instance_id()],"Stage recreated")
		print(mode,": ",final_hits," notes, ",sections.size()," sections, ",quality)
		if main.performance!=null:
			main._end_play()
	main._start()
	var fresh = main.performance
	key(KEY_5,true)
	key(KEY_5,true,true)
	check(fresh.band.active.size()==1 and fresh.hits==0,"Free strike, echo, or restart failed")
	key(KEY_5,false)
	main._end_play()
	main.queue_free()
	for frame in 50:
		OS.delay_msec(12)
		await process_frame
	print("Realtime score: ",failures)
	quit(0 if failures.is_empty() else 1)
