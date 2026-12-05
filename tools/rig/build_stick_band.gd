extends SceneTree
## 生成四位乐手的火柴人场景。运行：
##   godot --headless --path . --script res://tools/rig/build_stick_band.gd
## 输出 scenes/band/{guitar,bass,keys,drummer}.tscn。骨架、控制器和乐器都在场景里，
## 之后可以直接在 Godot 里调整。动画由 tools/rig/build_stick_anims.gd 单独生成。

const Parts := preload("res://tools/rig/rig_parts.gd")
const Defs := preload("res://tools/rig/role_defs.gd")
const Spec := preload("res://scripts/rig/rig_spec.gd")
const IK := preload("res://scripts/rig/stick_ik.gd")
const PERFORMER := preload("res://scripts/game/performer.gd")
const BEAM := preload("res://shaders/beam.gdshader")
const MATERIAL_DIR := "res://assets/band/materials/"

const TINT := {
	"guitar": Color("54D0EC"), "keys": Color("FFB1E9"), "bass": Color("B7A8FF"), "drummer": Color("FAC374"),
}


func _initialize() -> void:
	for role in Spec.ROLES:
		var scene := build(role)
		var packed := PackedScene.new()
		packed.pack(scene)
		var path := "res://scenes/band/%s.tscn" % role
		var err := ResourceSaver.save(packed, path)
		print(path, " ", "ok" if err == OK else "error %d" % err)
		scene.free()
	quit()


func build(role: String) -> Node3D:
	var root := Node3D.new()
	root.name = role.capitalize()
	var body := Parts.material(Color("FFF6EA"), 0.0)
	var tint: Color = TINT[role]
	var accent := Parts.material(tint, 0.85)
	var dark := Parts.material(tint, 0.2, 0.85)

	var rig := Node3D.new()
	rig.name = "Rig"
	root.add_child(rig)
	var rest: Array = Defs.rest(role)
	var markers := ["HandR", "HandL", "FootR", "FootL"]
	for i in markers.size():
		var m := Node3D.new()
		m.name = markers[i]
		m.position = rest[i]
		rig.add_child(m)
		var hit := Node3D.new()
		hit.name = "Hit"
		m.add_child(hit)
	var poles := Defs.poles(role)
	for pole_name: String in poles:
		var pole := Marker3D.new()
		pole.name = pole_name
		pole.position = poles[pole_name]
		rig.add_child(pole)
	for bone: String in Spec.LAYER_BONES:
		for prefix in ["Idle", "Hit"]:
			var l := Node3D.new()
			l.name = prefix + bone
			rig.add_child(l)

	var skel := Parts.skeleton(Defs.hips_y(role))
	root.add_child(skel)
	_figure(skel, role)
	var ik := IK.new()
	ik.name = "IK"
	ik.rig_path = NodePath("../Rig")
	ik.hand_anchor = Defs.anchor(role)
	skel.add_child(ik)

	var gear := Node3D.new()
	gear.name = "Gear"
	root.add_child(gear)
	match role:
		"guitar":
			_guitar(skel, role)
		"bass":
			_guitar(skel, role)
		"keys":
			_keys(gear)
		"drummer":
			_drums(gear, skel, accent, dark, body)

	_effects(root, role, tint)
	root.set_script(PERFORMER)
	root.set("role", role)
	var player := AnimationPlayer.new()
	player.name = "Idle"
	root.add_child(player)
	var hit_player := AnimationPlayer.new()
	hit_player.name = "Play"
	root.add_child(hit_player)
	Parts.own(root, root)
	return root


## 追光和起音火花。Performer 脚本按名字找到它们，每帧调光束亮度，起音时重放火花。
func _effects(root: Node3D, role: String, tint: Color) -> void:
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.10
	cone.bottom_radius = 1.05
	cone.height = 7.0
	cone.radial_segments = 28
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	beam.mesh = cone
	var bm := ShaderMaterial.new()
	bm.shader = BEAM
	bm.set_shader_parameter("tint", tint)
	bm.set_shader_parameter("intensity", 0.34)
	bm.set_shader_parameter("seed", float(Spec.ROLES.find(role)) * 1.9)
	bm.set_shader_parameter("cone_height", 7.0)
	beam.material_override = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = Vector3(0.0, 3.5, 0.15)
	root.add_child(beam)

	var sparks := GPUParticles3D.new()
	sparks.name = "Sparks"
	sparks.position = Defs.marker(role)
	sparks.amount = 22
	sparks.lifetime = 1.15
	sparks.one_shot = true
	sparks.explosiveness = 0.92
	sparks.emitting = false
	sparks.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.22
	pm.direction = Vector3(0.0, 1.0, 0.35)
	pm.spread = 62.0
	pm.initial_velocity_min = 0.9
	pm.initial_velocity_max = 2.8
	pm.gravity = Vector3(0.0, -1.1, 0.0)
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.color = Color(tint.r, tint.g, tint.b, 1.0)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	sparks.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.075, 0.075)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad.material = sm
	sparks.draw_pass_1 = quad
	root.add_child(sparks)


## 身体来自 Blender（tools/blender/build_performers.py）：带蒙皮的网格，骨骼名与 RigSpec 一致。
## 这里只取网格和蒙皮，挂到场景自己的骨架上，再按材质名换成项目里的着色器材质。
func _figure(skel: Skeleton3D, role: String) -> void:
	var packed: PackedScene = load("res://assets/band/figures/%s.glb" % role)
	var glb := packed.instantiate()
	var source: MeshInstance3D = glb.find_children("*", "MeshInstance3D", true, false)[0]
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	var mesh: ArrayMesh = source.mesh.duplicate()
	for i in mesh.get_surface_count():
		var named := mesh.surface_get_material(i)
		var key := named.resource_name if named != null else "cream"
		mesh.surface_set_material(i, load(MATERIAL_DIR + key + ".tres"))
	mi.mesh = mesh
	mi.skin = source.skin
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 0.6
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	glb.free()


## 乐器来自 Blender（assets/band/gear/*.glb），坐标和人物同一个空间。
## 材质按名字换成 assets/band/materials 里的着色器材质，和人物共用一套光照。
func _gear_mesh(parent: Node3D, name: String, offset := Vector3.ZERO) -> MeshInstance3D:
	var packed: PackedScene = load("res://assets/band/gear/%s.glb" % name)
	var glb := packed.instantiate()
	var source: MeshInstance3D = glb.find_children("*", "MeshInstance3D", true, false)[0]
	var mi := MeshInstance3D.new()
	mi.name = name.capitalize()
	var mesh: ArrayMesh = source.mesh.duplicate()
	for i in mesh.get_surface_count():
		var named := mesh.surface_get_material(i)
		var key := named.resource_name if named != null else "dark"
		mesh.surface_set_material(i, load(MATERIAL_DIR + key + ".tres"))
	mi.mesh = mesh
	mi.position = offset
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	glb.free()
	return mi


## 琴挂在脊柱骨骼上，所以躯干摆动时琴和手一起动。
func _guitar(skel: Skeleton3D, role: String) -> void:
	var holder := Parts.attach(skel, "Spine", "InstrumentMount")
	_gear_mesh(holder, role, -Defs.spine(role))


func _keys(gear: Node3D) -> void:
	_gear_mesh(gear, "keys")


func _drums(gear: Node3D, skel: Skeleton3D, accent: Material, dark: Material, body: Material) -> void:
	Parts.cylinder(gear, Vector3(0, 0.30, -0.05), 0.20, 0.04, Vector3.UP, dark, "Stool")
	Parts.cylinder(gear, Vector3(0, 0.15, -0.05), 0.014, 0.30, Vector3.UP, dark, "StoolPost")
	for pad: String in ["snare", "tom1", "tom2"]:
		var c: Vector3 = Defs.PADS[pad] - Vector3(0, 0.02, 0)
		Parts.cylinder(gear, c, 0.15 if pad == "snare" else 0.13, 0.07, Vector3.UP, accent, "Drum_" + pad)
		Parts.cylinder(gear, c + Vector3(0, 0.040, 0), 0.138 if pad == "snare" else 0.118, 0.008, Vector3.UP, body, "Head_" + pad)
	var floor_tom: Vector3 = Defs.PADS["floor"]
	Parts.cylinder(gear, floor_tom - Vector3(0, 0.12, 0), 0.19, 0.30, Vector3.UP, accent, "Drum_floor")
	Parts.cylinder(gear, floor_tom + Vector3(0, 0.035, 0), 0.178, 0.008, Vector3.UP, body, "Head_floor")
	Parts.cylinder(gear, Defs.KICK, 0.27, 0.30, Vector3.BACK, accent, "Kick")
	Parts.cylinder(gear, Defs.KICK + Vector3(0, 0, 0.16), 0.255, 0.008, Vector3.BACK, body, "KickHead")
	var hat: Vector3 = Defs.PADS["hat"]
	Parts.cylinder(gear, hat, 0.15, 0.012, Vector3.UP, body, "HatTop")
	Parts.cylinder(gear, hat - Vector3(0, 0.04, 0), 0.15, 0.012, Vector3.UP, body, "HatBottom")
	Parts.cylinder(gear, hat - Vector3(0, 0.41, 0), 0.010, 0.76, Vector3.UP, dark, "HatStand")
	var crash: Vector3 = Defs.PADS["crash"]
	Parts.cylinder(gear, crash, 0.20, 0.010, Vector3.UP, body, "Crash")
	Parts.cylinder(gear, crash - Vector3(0, 0.55, 0), 0.010, 1.10, Vector3.UP, dark, "CrashStand")
	# 鼓槌挂在手上，槌尖朝前下方。
	for hand in ["HandR", "HandL"]:
		var h := Parts.attach(skel, hand, "Stick_" + hand)
		Parts.capsule(h, Vector3(0, 0.025, -0.07), Defs.STICK_TIP, 0.0085, body, "Mesh")
