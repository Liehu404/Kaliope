extends SceneTree
## godot --headless --fixed-fps 60 --script res://tests/stage_vfx.gd

var failures: Array[String] = []


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)


func active(vfx: StageVfx) -> Array[Node]:
	return vfx.get_children().filter(func(cue): return cue is StageVfx.Cue and cue.visible)


func strike(node: Node, key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = down
	node.play_input(event)


func run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var main := current_scene
	var clock := root.get_node("Clock")
	var stage: Node = main.stage
	var vfx: StageVfx = stage.vfx
	check(active(vfx).is_empty(), "Title already shows performance cues")
	main._start()
	var perf: Node = main.performance
	var offset: float = root.get_node("G").offset_ms * 0.001
	var first_beat_time: float = clock.beat_to_time(0.0)
	clock._seek(first_beat_time + offset)
	clock._bed.stop()
	for key: Key in [KEY_1, KEY_2, KEY_3, KEY_4]:
		strike(perf, key, true)
		strike(perf, key, false)
	var cues := active(vfx)
	check(perf.hits == 4 and cues.size() == 4, "An ensemble hit did not produce four cues")
	var shapes := {}
	var surfaces := {}
	for cue in cues:
		shapes[cue.shape] = true
		surfaces[cue.form.mesh] = true
		check(cue.rank == StageVfx.Hit.PERFECT and cue.form.visible and cue.stamp.visible and cue.rise.visible,
			"A perfect should draw both wave planes and the texture")
		check(cue.form.mesh.get_surface_count() > 0, "A cue has no 3D geometry")
		check(cue.width <= 0.91 and cue.rise.scale.y < 0.75, "An ordinary note grew beyond the compact limits")
	check(shapes.size() == 4 and surfaces.size() == 4, "Four instruments should use four different meshes")
	var kick := ConcertTimbre.sample("kit_kick")
	var crash := ConcertTimbre.sample("kit_crash")
	check(kick.x > crash.x and crash.y > kick.y, "The actual crash should be brighter than the kick")
	check_response(stage)

	vfx.clear()
	clock._seek(first_beat_time + offset + 0.42)
	clock._bed.stop()
	strike(perf, KEY_1, true)
	strike(perf, KEY_1, false)
	cues = active(vfx)
	check(cues.size() == 1 and cues[0].rank == StageVfx.Hit.FREE and not cues[0].form.visible,
		"Free play should use only the small texture cue")

	vfx.clear()
	clock._seek(clock.beat_to_time(1.5) + offset + 0.10)
	clock._bed.stop()
	strike(perf, KEY_1, true)
	strike(perf, KEY_1, false)
	cues = active(vfx)
	check(cues.size() == 1 and cues[0].rank == StageVfx.Hit.GOOD, "A late hit lost its good feedback")

	vfx.clear()
	clock._seek(clock.beat_to_time(16.0))
	clock._bed.stop()
	clock.section_changed.emit(clock.section_at(5))
	cues = active(vfx)
	check(cues.size() == 1 and cues[0].shape == StageVfx.Shape.ACCENT, "Section has no stage-wide cue")
	stage.accent_combo(12)
	check(active(vfx).size() == 1, "Section and combo accents should not stack")
	vfx.clear()
	stage.accent_combo(12)
	check(active(vfx).is_empty() and stage._combo_flash > 0.99, "Combo milestone should chase the lights without a large ring")

	vfx.clear()
	for i in 80:
		stage.strike(stage.members.guitar, 1.0, Color.WHITE, StageVfx.Hit.PERFECT)
	check(active(vfx).size() == StageVfx.MAX_PER_INSTRUMENT, "Rapid play exceeded the per-instrument cue budget")
	check(vfx._particles._drops.size() <= vfx._particles.CAPACITY, "Rapid play exceeded the particle budget")
	for i in 66:
		clock._bed.stop()
		await process_frame
	check(active(vfx).is_empty() and not vfx.is_processing(), "Faded cues still process")
	check_chorus(stage)
	main._end_play()
	check(active(vfx).is_empty(), "Cues survived leaving performance")

	var imported: Node = load("res://scripts/game/chart_performance.gd").new()
	main.add_child(imported)
	var chart := {"bpm": 120.0, "length": 4.0, "lanes": [
		[{"t": 0.5, "sub": 0}], [{"t": 0.5}], [{"t": 0.5}],
	]}
	var started: bool = await imported.start(main.rig, stage, chart, "res://audio/bed.ogg")
	check(started, "Cannot start imported chart")
	if started:
		clock._seek(0.52)
		clock._bed.stop()
		for key: Key in [KEY_1, KEY_4, KEY_7]:
			strike(imported, key, true)
			strike(imported, key, false)
		imported._flush_fx()
		check(imported.hits == 3 and active(vfx).size() == 3, "Imported hits did not use the shared stage cues")
		clock._seek(2.5)
		clock._bed.stop()
		strike(imported, KEY_D, true)
		strike(imported, KEY_D, false)
		imported._flush_fx()
		check(active(vfx).size() == 3, "Imported miss produced a full hit cue")
		clock._seek(1.55)
		clock._bed.stop()
		imported._process(0.0)
		check(stage.look == "ink", "A short imported song did not reach its inferred chorus look")
		stage._reveal_tw.custom_step(0.41)
		check(stage._ink_weight > 0.99, "Imported chorus finished before the ink could fill the screen")
		imported.close()
		check(active(vfx).is_empty(), "Imported return left cues visible")

	main.queue_free()
	for i in 30:
		OS.delay_msec(4)
		await process_frame
	print("Stage VFX: ", failures)
	quit(0 if failures.is_empty() else 1)


func check_response(stage: Node) -> void:
	var guitar: Performer = stage.members.guitar
	var vfx: StageVfx = stage.vfx
	vfx.clear()
	stage.strike(guitar, 0.40, Color.CYAN, StageVfx.Hit.GOOD, "", 0, Vector3(0.7, 0.2, 0.3), 0)
	var weak := active(vfx)[0]
	var quiet: Vector4 = stage._note_lights[0]
	stage.strike(guitar, 1.0, Color.CYAN, StageVfx.Hit.PERFECT, "", 0, Vector3(0.4, 0.8, 0.8), 24)
	var strong := active(vfx)[1]
	var bright: Vector4 = stage._note_lights[0]
	check(strong.width > weak.width and strong.gain > weak.gain and strong.life > weak.life,
		"Force and sustain should change wave size, energy and duration")
	check(bright.y > quiet.y and bright.z > quiet.z and bright.w == 1.0,
		"The light chase did not receive strength, brightness and streak")


func check_chorus(stage: Node) -> void:
	var projection := stage.get_node("World/ConcertSet/PanoramicProjection") as MeshInstance3D
	var material := projection.material_override as ShaderMaterial
	var backdrop := stage.get_node("BackdropMap") as SubViewport
	check(material.get_shader_parameter("backdrop_map") == backdrop.get_texture(),
		"Stage-wide projection has no active texture")
	stage.director._on_bar(29)
	check(stage.look == "ink" and stage._looks.ink.material.shader == preload("res://shaders/look_ink.gdshader"),
		"First chorus did not use the historical ink shader")
	var origin: Vector3 = stage.members.drummer.marker("crash")
	check(stage._ink_origin.is_equal_approx(origin) and stage.vfx._ink_stamp.visible,
		"The stage downbeat should burst from the actual crash cymbal without a player input")
	check(stage.vfx._particles._drops.size() == stage.vfx._particles.INK_COUNT and stage.rig._chorus_at == 0.0,
		"The chorus downbeat is missing its particles or camera beat")
	stage._reveal_tw.custom_step(0.22)
	stage._process(0.0)
	var front: Vector4 = material.get_shader_parameter("ink_wave")
	check(front.z > 0.0 and front.z < stage.INK_REACH and front.w == 1.0,
		"The chorus front should travel across the stage before filling it")
	check(stage._floor.get_shader_parameter("ink_wave") == front and stage._concert._fixtures.get_shader_parameter("ink_wave") == front,
		"Floor, panorama, and lighting must share the same impact source and radius")
	stage._reveal_tw.custom_step(2.0)
	check(stage._ink_weight > 0.99 and not stage._looks.fluid.visible, "Ink transition did not fill the stage")
	stage.director._on_bar(45)
	check(stage.look == "ribbon", "Verse did not leave the ink scene")
	stage.director._on_bar(81)
	check(stage.look == "ink", "Final chorus did not return to ink")
