extends SceneTree
## godot --headless --path . --fixed-fps 30 --script tests/frog_rig.gd
## 新骨架要在源项目和独立资源包里都能加载，还要能通过席位的正常入口驱动。

var failures: Array[String] = []
var hand_motion := {}
var last_hand := {}
var foot_at := {}
var largest_step := {}
var pelvis_range := {}
var repair_peak := {}

const INSTRUMENT_SHADING := preload("res://shaders/instrument_pbr.gdshader")
const SKIN_SHADING := preload("res://shaders/frog_skin.gdshader")
const APPEARANCES := {"drummer": 0, "bass": 1, "guitar": 2, "keys": 3}

const LIMB_JOINTS := [
	"ForeArmR", "HandR", "ShinR", "FootR", "ForeArmL", "HandL", "ShinL", "FootL",
]

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message):
		failures.append(message)

func sample(role: String, sk: Skeleton3D) -> void:
	var hand := sk.get_bone_global_pose(sk.find_bone("HandR")).origin
	check(hand.is_finite(), role + " wrist has an invalid transform")
	if last_hand.has(role):
		var travel := hand.distance_to(last_hand[role])
		hand_motion[role] += travel
		largest_step[role] = maxf(largest_step.get(role, 0.0), travel)
	last_hand[role] = hand
	for joint: String in LIMB_JOINTS:
		var i := sk.find_bone(joint)
		var parent := sk.get_bone_global_pose(sk.get_bone_parent(i))
		var actual := sk.get_bone_global_pose(i).origin.distance_to(parent.origin)
		check(absf(actual - sk.get_bone_rest(i).origin.length()) < 0.0001,
			role + " changed the length of " + joint)
	if role != "drummer":
		for side in ["R", "L"]:
			var ball := sk.get_bone_global_pose(sk.find_bone("Ball" + side)).origin
			var key: String = role + side
			if not foot_at.has(key):
				foot_at[key] = ball
			check(ball.distance_to(foot_at[key]) < 0.018, role + " has a sliding foot")

	if role in ["guitar", "bass"]:
		var x := sk.get_bone_global_pose(sk.find_bone("Hips")).origin.x
		var span: Vector2 = pelvis_range.get(role, Vector2(x, x))
		pelvis_range[role] = Vector2(minf(x, span.x), maxf(x, span.y))
		var body := sk.get_node("Body") as MeshInstance3D
		for i in (body.mesh as ArrayMesh).get_blend_shape_count():
			var amount := body.get_blend_shape_value(i)
			check(amount >= 0.0 and amount <= 1.0, role + " has an invalid corrective")
			repair_peak[role] = maxf(repair_peak.get(role, 0.0), amount)


func check_weights(sk: Skeleton3D, body: MeshInstance3D) -> void:
	var has_helper := false
	for surface in body.mesh.get_surface_count():
		var arrays := body.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		for vertex in points.size():
			var total := 0.0
			for i in range(vertex * 4, vertex * 4 + 4):
				total += weights[i]
				if weights[i] <= 0.0001:
					continue
				var bound := body.skin.get_bind_name(joints[i])
				if points[vertex].y >= 1.43:
					check(bound == &"Head", "Painted eyes and mouth must follow the head rigidly")
				if points[vertex].y > 0.68 and points[vertex].y < 1.08 and absf(points[vertex].x) < 0.16:
					check(bound in [&"Spine", &"Chest", &"Hips", &"Belly"],
						"An arm or leg pulls on the central belly")
				has_helper = has_helper or String(bound).contains("Deform")
			check(absf(total - 1.0) < 0.0005, "Weight sum differs from one")
	check(has_helper and sk.find_bone("ElbowDeformR") >= 0, "Joint volume helper is missing")


func check_appearance(role: String, body: MeshInstance3D) -> void:
	var face_materials := 0
	for i in body.mesh.get_surface_count():
		var material := body.get_surface_override_material(i) as ShaderMaterial
		check(material != null, role + " has no appearance override")
		if material:
			check(material.shader == SKIN_SHADING, role + " skin is not using the stage lighting")
			check(material.get_shader_parameter("appearance") == APPEARANCES[role], role + " uses another seat's appearance")
			check(material.get_shader_parameter("painted") is Texture2D, role + " lost the painted skin")
			if material.get_shader_parameter("face_surface"):
				face_materials += 1
	check(face_materials == 1, role + " does not preserve its painted face")


func check_stage_shading(stage: Node) -> void:
	var world := stage.get_node("World/Environment") as WorldEnvironment
	var lighting := world.environment
	check(lighting.sky != null and lighting.reflected_light_source == Environment.REFLECTION_SOURCE_SKY, "Studio reflection environment missing")
	check(lighting.ssao_enabled and lighting.glow_enabled and lighting.tonemap_mode == Environment.TONE_MAPPER_LINEAR, "Printed stage lighting pipeline missing")
	check(stage.get_node("World/Studio/Key").shadow_enabled, "Stage key no longer casts shadows")
	for role in ["guitar", "bass", "keys"]:
		var actor: Performer = stage.members[role]
		var path: String = "Gear/Keys" if role == "keys" else "Skeleton/InstrumentMount/" + role.capitalize()
		var prop := actor.get_node(path) as MeshInstance3D
		check(prop.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, role + " prop lost its shadows")
		var finishes := {}
		for i in prop.mesh.get_surface_count():
			var material := prop.get_active_material(i) as ShaderMaterial
			check(material != null and material.shader == INSTRUMENT_SHADING, role + " prop lost a PBR surface")
			if material:
				finishes[material.get_shader_parameter("finish")] = true
		check(finishes.has(0) and finishes.has(1) and finishes.has(2), role + " prop lost lacquer, wood or metal")
	var drummer: Performer = stage.members.drummer
	var cymbal := drummer.get_node("Gear/Crash").material_override as ShaderMaterial
	var head := drummer.get_node("Gear/Head_snare").material_override as ShaderMaterial
	check(cymbal.shader == INSTRUMENT_SHADING and cymbal.get_shader_parameter("finish") == 6, "Cymbal finish missing")
	check(head.shader == INSTRUMENT_SHADING and head.get_shader_parameter("finish") == 5, "Drumhead finish missing")


func check_print_pipeline(main: Node) -> void:
	var camera := main.get_node("CameraRig/Camera") as Camera3D
	var pass_mesh := camera.get_node("StagePrint") as MeshInstance3D
	var ink := pass_mesh.material_override as ShaderMaterial
	check(ink.shader == preload("res://shaders/stage_print.gdshader") and ink.render_priority == -128,
		"Opaque print pass must be first in transparencies")
	check(pass_mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"Fullscreen print pass casts a shadow")
	var effects := camera.compositor.compositor_effects
	check(effects.size() == 1, "Stage HDR finish is missing")
	if effects.size() == 1:
		var finish: CompositorEffect = effects[0]
		check(finish.effect_callback_type == CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
			and finish.access_resolved_color, "HDR finish does not run after transparencies with resolved color")
	var hud := load("res://scenes/ui/live_score.tscn").instantiate() as CanvasLayer
	check(main.get_node("Post").layer < hud.layer, "Stage flash covers the score")
	hud.free()


func run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var main := current_scene
	check_stage_shading(main.stage)
	check_print_pipeline(main)
	var shared_mesh: Mesh
	for role: String in main.stage.members:
		var actor: Performer = main.stage.members[role]
		var sk := actor.get_node("Skeleton") as Skeleton3D
		var body := sk.get_node("Body") as MeshInstance3D
		check(sk.get_bone_count() == 55, role + " skeleton mismatch")
		check(sk.get_node("IK").seat == role, role + " using another seat's pose")
		if shared_mesh == null:
			shared_mesh = body.mesh
			check((shared_mesh as ArrayMesh).get_blend_shape_count() == 10, "Missing posed surface correctives")
			check_weights(sk, body)
		check(body.mesh == shared_mesh, role + " uses a separate mesh")
		check_appearance(role, body)
		check(sk.has_node("Skirt") == (role == "bass"), role + " has the wrong costume")
		check(body.skin.get_bind_count() == 55, role + " skin is incomplete")
		for i in body.skin.get_bind_count():
			check(sk.find_bone(body.skin.get_bind_name(i)) >= 0, role + " missing bind name")
		for i in shared_mesh.get_surface_count():
			var mat := shared_mesh.surface_get_material(i) as BaseMaterial3D
			check(mat != null and mat.albedo_texture != null, role + " missing paint")
		var player := actor.get_node("Play") as AnimationPlayer
		for clip: StringName in player.get_animation_list():
			var animation := player.get_animation(clip)
			for side in ["L", "R"]:
				check(animation.find_track(NodePath("Wrist" + side), Animation.TYPE_ROTATION_3D) >= 0, str(clip) + " missing wrist")
				for finger in ["thumb", "index", "middle", "outer"]:
					check(animation.find_track(NodePath("Wrist" + side + ":" + finger), Animation.TYPE_VALUE) >= 0, str(clip) + " missing finger")
		hand_motion[role] = 0.0
		sk.get_node("IK").modification_processed.connect(sample.bind(role, sk))
	main.stage.set_process(false)
	for frame in 92:
		for actor: Performer in main.stage.members.values():
			actor.bpm = 144.0
			actor.beat = frame * actor.get_process_delta_time() * (actor.bpm / 60.0)
		if frame % 6 == 0:
			for actor: Performer in main.stage.members.values():
				var lane := 0 if frame < 24 else int(frame / 6.0) % 4
				actor.play(lane, 0.93, 1 if frame % 12 == 0 else -1)
		await process_frame
	for role: String in hand_motion:
		check(hand_motion[role] > 0.10, role + " wrist did not move")
		check(largest_step[role] < (0.30 if role == "drummer" else 0.15),
			"%s wrist jumped %.3f m during a retrigger" % [role, largest_step[role]])
	# Freely play each stroke at its nominal speed for contact checks.
	for actor: Performer in main.stage.members.values():
		actor.bpm = Performer.BASE_BPM
		actor.get_node("Play").speed_scale = 1.0
	print("Largest wrist steps: ", largest_step)
	await check_drum_contacts(main.stage.members.drummer)
	for role in ["guitar", "bass"]:
		var span: Vector2 = pelvis_range[role]
		check(span.y - span.x > 0.045, role + " does not transfer weight laterally")
		check(repair_peak.get(role, 0.0) > 0.5, role + " does not activate its posed surface correctives")
		await check_string_posture(main.stage.members[role])
	await check_skirt(main.stage.members.bass)
	print("Four-seat rig: ", hand_motion, " failures: ", failures)
	quit(0 if failures.is_empty() else 1)

## 在修改器发出信号时读最终骨姿。该帧结束之后，引擎会恢复修改前的姿态。
func check_drum_contacts(drummer: Performer) -> void:
	var sk := drummer.get_node("Skeleton") as Skeleton3D
	var modifier := sk.get_node("IK") as SkeletonModifier3D
	var player := drummer.get_node("Play") as AnimationPlayer
	drummer.play(0, 1.0)
	player.advance(0.21)
	drummer.play(0, 1.0)
	check(player.current_animation == "crash" and player.current_animation_position < 0.035, "Repeated crash did not restart")
	var gestures := [
		["crash", "Crash", "R"], ["tom1", "Head_tom1", "R"], ["tom2", "Head_tom2", "L"],
		["floor", "Head_floor", "R"], ["snare", "Head_snare", "L"], ["hat", "HatTop", "L"],
	]
	for spec: Array in gestures:
		var head := drummer.get_node("Gear/" + spec[1]) as MeshInstance3D
		var stick := sk.get_node("Stick_Hand" + spec[2] + "/Mesh") as MeshInstance3D
		var wrist := sk.find_bone("Hand" + spec[2])
		var cap := stick.mesh as CapsuleMesh
		var tip := stick.transform * (Vector3.UP * cap.height * 0.5)
		var other_tip := stick.transform * (Vector3.DOWN * cap.height * 0.5)
		if other_tip.z > tip.z:
			tip = other_tip
		var best := [INF, 0.0]
		var record := func():
			var relative := sk.get_bone_global_pose(wrist) * tip - head.position
			var outside := maxf(0.0, Vector2(relative.x, relative.z).length() - (head.mesh as CylinderMesh).top_radius)
			var error := Vector2(outside, relative.y - (head.mesh as CylinderMesh).height * 0.5).length()
			if error < best[0]:
				best[0] = error
				best[1] = sk.get_bone_global_pose(wrist).origin.y - head.position.y
		modifier.modification_processed.connect(record)
		player.stop(true)
		player.play(spec[0])
		for frame in 28:
			await process_frame
		modifier.modification_processed.disconnect(record)
		# At 30 Hz the exact point of contact can fall between samples.
		check(best[0] < 0.025, "%s tip missed the drum by %.3f m" % [spec[0], best[0]])
		check(best[1] > 0.070, "%s wrist clipped the drum surface" % spec[0])


func check_string_posture(actor: Performer) -> void:
	var sk := actor.get_node("Skeleton") as Skeleton3D
	var modifier := sk.get_node("IK") as SkeletonModifier3D
	var player := actor.get_node("Play") as AnimationPlayer
	var prop := sk.get_node("InstrumentMount").get_child(0) as MeshInstance3D
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for note in ["note_0", "note_3", "strum_down"]:
		player.stop(true)
		player.play(note)
		player.seek(0.099, true)
		await modifier.modification_processed
		var prop_space := (sk.get_bone_global_pose(sk.find_bone("Spine")) * prop.transform).affine_inverse()
		var wrist_l := sk.get_bone_global_pose(sk.find_bone("HandL")).origin
		var wrist_r := sk.get_bone_global_pose(sk.find_bone("HandR")).origin
		var elbow_l := sk.get_bone_global_pose(sk.find_bone("ForeArmL")).origin
		var elbow_r := sk.get_bone_global_pose(sk.find_bone("ForeArmR")).origin
		var press := prop_space * sk.get_bone_global_pose(sk.find_bone("IndexTipL")).origin
		var pick := prop_space * sk.get_bone_global_pose(sk.find_bone("IndexTipR")).origin
		check(wrist_l.y - elbow_l.y > 0.045, actor.role + " fretting elbow rises too close to the wrist")
		check(wrist_r.x - elbow_r.x > 0.078, actor.role + " picking elbow drifted over the guitar body")
		check(absf(press.z - 0.185) < 0.041, actor.role + " fretting finger leaves the string plane")
		check(absf(pick.z - 0.19) < 0.045, actor.role + " picking finger leaves the string plane")


func check_skirt(actor: Performer) -> void:
	var sk := actor.get_node("Skeleton") as Skeleton3D
	var skirt := sk.get_node("Skirt") as MeshInstance3D
	var modifier := sk.get_node("IK") as SkeletonModifier3D
	var hips := sk.find_bone("Hips")
	var elapsed := 0.0
	var belt := Vector3.ZERO
	var quiet_hem := Vector3.ZERO
	var last_drape := Vector3.ZERO
	var lag_distance := 0.0
	while elapsed < 2.5:
		actor.beat += actor.get_process_delta_time() * 2.4
		actor.featured = elapsed > 0.65 and elapsed < 1.47
		await modifier.modification_processed
		var arrays := skirt.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var inverse := sk.get_bone_global_pose(hips).affine_inverse()
		var top := inverse * vertices[0]
		# UVs reach their largest Y at the free hem. The last strip turns in at the waist.
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var hem := uv.find(Vector2(0.0, 1.0))
		var bottom := inverse * vertices[hem]
		check(top.is_finite() and bottom.is_finite(), "Skirt produced a non-finite vertex")
		if elapsed <= 0.0:
			belt = top
		check(top.distance_to(belt) < 0.007, "Waistband detached from the pelvis")
		if elapsed < 0.65:
			quiet_hem = bottom
		elif elapsed < 1.50:
			lag_distance = maxf(lag_distance, absf(bottom.z - quiet_hem.z))
		check(top.y - bottom.y > 0.235 and top.y - bottom.y < 0.45, "Skirt hem collapsed or overstretched")
		last_drape = bottom
		elapsed += actor.get_process_delta_time()
	check(lag_distance > 0.033, "Hem lacks inertia when the bassist steps forward")
	check(absf(last_drape.z - quiet_hem.z) < 0.095, "Hem stayed displaced after returning")
