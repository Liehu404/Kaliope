class_name Stage
extends Node3D
## 舞台：液化背景墙、地面、太阳盘、漂浮的几何体、聚光束、段落名大字。
## 全部取全局色板，换段落时整张画面一起换色。

const Member := preload("res://scripts/game/band_member.gd")
var members := {}
var soloist: Member
var wall: MeshInstance3D
var wall_mat: ShaderMaterial
var floor_mesh: MeshInstance3D
var floor_mat: ShaderMaterial
var sun: MeshInstance3D
var poster: Label3D
var poster_sub: Label3D
var beams: Array[Node3D] = []
var beam_mats: Array[StandardMaterial3D] = []
var _t := 0.0
var _poster_tw: Tween


func _ready() -> void:
	_build_wall()
	_build_floor()
	_build_sun()
	_build_band()
	_build_beams()
	_build_poster()


func _build_wall() -> void:
	wall_mat = ShaderMaterial.new()
	wall_mat.shader = load("res://shaders/concert_wall.gdshader")
	var q := QuadMesh.new()
	q.size = Vector2(64, 36)
	wall = Mat.mesh(self, q, wall_mat, Vector3(0, 6.5, -16))


func _build_floor() -> void:
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = load("res://shaders/concert_floor.gdshader")
	var q := PlaneMesh.new()
	q.size = Vector2(80, 60)
	floor_mesh = Mat.mesh(self, q, floor_mat, Vector3(0, 0, -6))


func _build_sun() -> void:
	sun = Mat.mesh(self, Geo.prism(96, 3.9, 0.12), Mat.flat(Color("FFD998")), Vector3(-1.2, 4.45, -9))
	var ring := Mat.mesh(sun, Geo.ring(4.30, 4.27), Mat.flat(Color.WHITE, 1.0), Vector3(0, 0, 0.1))
	ring.rotation.x = PI / 2.0
	ring.scale = Vector3.ONE


func _build_band() -> void:
	var places := {"guitar":Vector3(0.35,0.02,0.95), "bass":Vector3(-2.65,0.02,-0.18),
			"keys":Vector3(2.9,0.26,-1.0), "drummer":Vector3(-1.13,0.77,-2.8)}
	for role in places:
		var member := Member.new()
		member.name = role
		member.position = places[role]
		member.rotation.y = {"guitar":-0.09,"bass":0.27,"keys":-0.29,"drummer":0.12}[role]
		add_child(member)
		member.setup(role, float(members.size()) * 1.31)
		members[role] = member
		if member.position.y > 0.1:
			var at := member.position
			Mat.mesh(self, Geo.box(2.8,at.y,2.5), Mat.flat(Color("323447")), Vector3(at.x,at.y*0.5,at.z+0.15))
			Mat.mesh(self, Geo.box(2.74,0.027,0.04), Mat.flat(Color("FFCA88")), Vector3(at.x,at.y-0.07,at.z+1.41))
	# Lighting towers, backline and floor wedges establish the distance of the stage.
	for side in [-1,1]:
		for pole in [-0.18,0.18]:
			Mat.mesh(self,Geo.box(0.08,6.4,0.08),Mat.flat(Color("343849")),Vector3(side*5.35+pole,3.2,-4.0))
		for i in 10:
			var bar := Mat.mesh(self,Geo.box(0.045,0.69,0.05),Mat.flat(Color("788291")),Vector3(side*5.35,0.35+i*0.61,-4.0))
			bar.rotation.z = 0.49 if i%2 == 0 else -0.49
		for i in 4:
			Mat.mesh(self,Geo.disc(0.13,0.16),Mat.flat(Color("FFE0A0"),1.3),Vector3(side*5.35,3.8+i*0.62,-3.85))
		var cab := Mat.mesh(self,Geo.box(1.04,0.52,0.67),Mat.flat(Color("2C3042")),Vector3(side*2.43,0.25,2.0))
		cab.rotation.x = -0.22
		for j in 6:
			Mat.mesh(cab,Geo.box(0.85,0.016,0.02),Mat.flat(Color("686979")),Vector3(0,-0.16+j*.065,.342))


func focus_instrument(slot: String) -> Member:
	var role: String = {"drums":"drummer","shaker":"drummer","bass":"bass",
		"keys":"keys","marimba":"keys","chords":"keys"}.get(slot,"guitar")
	if soloist:
		soloist.featured = false
	soloist = members[role]
	soloist.featured = true
	soloist.show_instrument("guitar" if slot == "lead" else slot)
	return soloist


func _build_beams() -> void:
	for i in 4:
		var pivot := Node3D.new()
		pivot.position = Vector3(-9.0 + i * 6.0, 14.0, -8.0)
		add_child(pivot)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.05
		cone.bottom_radius = 2.2
		cone.height = 22.0
		cone.radial_segments = 24
		var m := Mat.flat(Color(1, 1, 1, 0.1), 1.0, true)
		var mi := Mat.mesh(pivot, cone, m, Vector3(0, -11.0, 0))
		mi.set_meta("i", i)
		beams.append(pivot)
		beam_mats.append(m)


func _build_poster() -> void:
	poster = Geo.label(self, "KALIOPE", 2.45, Color.WHITE, "num", Vector3(0, 4.85, -7.5), 10)
	poster_sub = Geo.label(self, "", 0.48, Color.WHITE, "cn", Vector3(0, 3.28, -7.4), 10)


## 段落切换：大字从下方弹入，旧字冲出
func show_poster(text: String, sub: String = "", kind: String = "cn") -> void:
	poster.font = G.font(kind)
	poster.text = text
	poster_sub.text = sub
	if _poster_tw:
		_poster_tw.kill()
	poster.scale = Vector3(0.6, 0.6, 1.0)
	poster.position.y = 2.2
	poster.rotation.z = deg_to_rad(-6.0)
	_poster_tw = create_tween().set_parallel(true)
	_poster_tw.tween_property(poster, "scale", Vector3.ONE, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_poster_tw.tween_property(poster, "position:y", 4.85, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_poster_tw.tween_property(poster, "rotation:z", deg_to_rad(-2.0), 0.55)


func set_performing(on: bool) -> void:
	poster.visible = true
	poster_sub.visible = false
	if not on:
		for member in members.values():
			member.featured = false
			member.show_instrument(member.role)
		soloist = null
	wall_mat.set_shader_parameter("impact", 0.0)


func _process(dt: float) -> void:
	# 3D 舞台不便宜（着色器墙面、乐队模型、辉光）；标谱器盖住它时直接停掉整段更新
	if G.editor_covering:
		return
	_t += dt
	wall_mat.set_shader_parameter("T", _t)
	floor_mat.set_shader_parameter("T", _t)
	var bp := G.beat_pulse
	var pal := G.pal
	sun.scale = Vector3.ONE * (1.0 + bp * 0.012)
	sun.rotation.z = _t * 0.05
	for i in beams.size():
		var b := beams[i]
		b.rotation.z = sin(_t * 0.35 + i * 1.7) * 0.28 + (i - 1.5) * 0.12
		beam_mats[i].albedo_color = Color(pal[4].r, pal[4].g, pal[4].b, 0.045 + 0.05 * G.energy + 0.03 * bp)
	var tc := Color("FFF1CA")
	poster.modulate = Color(tc.r, tc.g, tc.b, 1.0)
	poster.outline_modulate = pal[0]
	poster_sub.modulate = pal[4]
	poster_sub.outline_modulate = pal[0]
	poster.position.x = sin(_t * 0.3) * 0.2
