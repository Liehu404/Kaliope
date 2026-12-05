extends SceneTree
## Rebuild the pose samples used by prepare_milk_frog.py.
## godot --headless --path . --fixed-fps 60 --script tools/concert/capture_milk_frog_poses.gd

# [morph, driver bone, seat, beat, strike clip, strike time]
const SAMPLES := [
	["PickingShoulder", "UpperArmR", "guitar", 0.55, "power", 0.113],
	["FrettingShoulder", "UpperArmL", "guitar", 1.3, "note_3", 0.126],
	["PickingElbow", "ForeArmR", "guitar", 1.76, "strum_down", 0.098],
	["FrettingElbow", "ForeArmL", "bass", 1.3, "note_3", 0.129],
	["PickingWrist", "HandR", "bass", 0.75, "note_2", 0.084],
	["FrettingWrist", "HandL", "guitar", 1.3, "note_1", 0.121],
	["HipR", "ThighR", "guitar", 3.14, "", 0.0],
	["HipL", "ThighL", "bass", 0.78, "", 0.0],
	["KneeR", "ShinR", "keys", 0.70, "", 0.0],
	["KneeL", "ShinL", "guitar", 1.27, "", 0.0],
]


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var output: Array[Dictionary] = []
	for spec: Array in SAMPLES:
		var actor := (load("res://scenes/band/%s.tscn" % spec[2]) as PackedScene).instantiate() as Performer
		root.add_child(actor)
		var rig := actor.get_node("Skeleton") as Skeleton3D
		var player := actor.get_node("Play") as AnimationPlayer
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		actor.beat = spec[3] - actor.phase
		if spec[4] != "":
			actor.energy = 0.7
			player.play(spec[4])
			player.seek(spec[5], true)
		await rig.get_node("IK").modification_processed
		var transforms := {}
		for i in rig.get_bone_count():
			var t := rig.get_bone_global_pose(i) * rig.get_bone_global_rest(i).affine_inverse()
			transforms[rig.get_bone_name(i)] = [_vec(t.basis.x), _vec(t.basis.y), _vec(t.basis.z), _vec(t.origin)]
		var q := rig.get_bone_pose_rotation(rig.find_bone(spec[1]))
		output.append({
			"name": spec[0], "bone": spec[1], "rotation": [_round(q.x), _round(q.y), _round(q.z), _round(q.w)],
			"skin": transforms,
		})
		actor.queue_free()
		await process_frame
	var file := FileAccess.open("res://tools/concert/source/milk_frog_poses.json", FileAccess.WRITE)
	if file == null:
		push_error("Could not write Milk Frog correctives: %s" % FileAccess.get_open_error())
		quit(1)
		return
	file.store_string("[\n" + ",\n".join(output.map(func(p): return JSON.stringify(p))) + "\n]\n")
	quit()


func _vec(v: Vector3) -> Array[float]:
	return [_round(v.x), _round(v.y), _round(v.z)]


func _round(x: float) -> float:
	return snappedf(x, 0.000001)
