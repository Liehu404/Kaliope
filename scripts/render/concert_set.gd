extends Node3D
## Curved projection, offset suspended rails, and discrete side spectrum arrays.

const WALL := preload("res://shaders/concert_wall.gdshader")
const FIXTURE := preload("res://shaders/spectrum_fixture.gdshader")
const SHAFT := preload("res://shaders/light_shaft.gdshader")
const HALF_ANGLE := 1.06
const WALL_RADIUS := 15.0
const WALL_DEPTH := -9.3
const WALL_HEIGHT := 9.0
const STEPS := 96

var wall_material := ShaderMaterial.new()
var _fixtures := ShaderMaterial.new()
var _haze: Array[MeshInstance3D] = []
var _moving_heads: Array[SpotLight3D] = []


func _ready() -> void:
	wall_material.shader = WALL
	wall_material.set_shader_parameter("panorama", true)
	_fixtures.shader = FIXTURE
	var backing := StandardMaterial3D.new()
	backing.albedo_color = Color("303951")
	backing.metallic = 0.62
	backing.roughness = 0.37

	var screen := SurfaceTool.new()
	screen.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in STEPS:
		var left := float(i) / STEPS
		var right := float(i + 1) / STEPS
		var a := _wall_point(left)
		var b := _wall_point(right)
		var top := Vector3.UP * WALL_HEIGHT
		_quad(screen, a, b, a + top, b + top, left, right)
	_panel("PanoramicProjection", _commit(screen), wall_material)

	for tier in 3:
		var structural := SurfaceTool.new()
		var luminous := SurfaceTool.new()
		structural.begin(Mesh.PRIMITIVE_TRIANGLES)
		luminous.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in STEPS:
			var left := float(i) / STEPS
			var right := float(i + 1) / STEPS
			var a := _rail_point(left, tier)
			var b := _rail_point(right, tier)
			var lower := Vector3.DOWN * (0.15 if tier == 0 else 0.076)
			var inlay := Vector3(0.0, -0.023, 0.056)
			_quad(structural, a + lower, b + lower, a, b, left, right)
			_quad(structural, a, b, a + Vector3.BACK * 0.13, b + Vector3.BACK * 0.13, left, right)
			_quad(luminous, a + lower * 0.65 + inlay, b + lower * 0.65 + inlay,
				a + inlay, b + inlay, left, right)
		_panel("SuspendedRail%d" % tier, _commit(structural), backing)
		var line := _panel("RailLight%d" % tier, _commit(luminous), _fixtures)
		line.set_instance_shader_parameter("fixture", Vector4(0.0, 0.0, 0.0, tier * 2.2))

	var housing := BoxMesh.new()
	housing.size = Vector3(0.20, 1.0, 0.26)
	var diode := QuadMesh.new()
	diode.size = Vector2(0.128, 1.0)
	for side in [-1.0, 1.0]:
		for index in 8:
			var group := Node3D.new()
			group.name = ("Left" if side < 0.0 else "Right") + "Spectrum%d" % index
			var x: float = side * (4.0 + index * 0.29)
			var height := 1.15 + 2.27 * sin(0.22 + float(index) * 0.22)
			group.position = Vector3(x, height * 0.5 - 0.02, -3.76 + index * 0.128)
			group.rotation.y = -side * 0.22
			add_child(group)
			var shell := _panel("Housing", housing, backing, group)
			shell.scale.y = height
			var luminous := _panel("Diodes", diode, _fixtures, group)
			luminous.scale.y = height * 0.89
			luminous.position.z = 0.134
			luminous.set_instance_shader_parameter("fixture",
				Vector4(1.0, index if side < 0.0 else 15 - index, 0.0 if side < 0.0 else 1.0, 0.0))
		_add_shaft(side, false)
		_add_shaft(side, true)
		_deck_lights(side)
		var spot := SpotLight3D.new()
		spot.name = "SweepLeft" if side < 0.0 else "SweepRight"
		spot.position = Vector3(side * 5.65, 4.4, -3.26)
		spot.spot_range = 9.2
		spot.spot_angle = 17.0
		spot.spot_angle_attenuation = 1.7
		spot.light_specular = 0.3
		add_child(spot)
		_moving_heads.append(spot)


func _deck_lights(side: float) -> void:
	for lane in 2:
		var ribbon := SurfaceTool.new()
		ribbon.begin(Mesh.PRIMITIVE_TRIANGLES)
		var radius := 4.66 + lane * 0.24
		var start := -1.42 if side > 0.0 else 1.72
		for i in 46:
			var u := float(i) / 46.0
			var v := float(i + 1) / 46.0
			var inner := radius - (0.030 if lane == 0 else 0.050)
			var a := start + u * 2.70
			var b := start + v * 2.70
			_quad(ribbon, _deck_point(a, inner), _deck_point(b, inner),
				_deck_point(a, radius), _deck_point(b, radius), u, v)
		var name_side := "Left" if side < 0.0 else "Right"
		var strip := _panel("Deck%s%d" % [name_side, lane], _commit(ribbon), _fixtures)
		strip.set_instance_shader_parameter("fixture", Vector4(2.0, 0.0, (side + 1.0) * 0.5, lane * 1.78))


func _deck_point(angle: float, radius: float) -> Vector3:
	return Vector3(cos(angle) * radius / 0.75 - 0.26, 0.018, sin(angle) * radius / 1.17 - 0.74)


func _wall_point(u: float) -> Vector3:
	var angle := lerpf(-HALF_ANGLE, HALF_ANGLE, u)
	return Vector3(sin(angle) * WALL_RADIUS, -0.16, WALL_DEPTH + (1.0 - cos(angle)) * WALL_RADIUS)


func _rail_point(u: float, tier: int) -> Vector3:
	var angle := lerpf(-1.10, 1.10, u)
	var x := sin(angle) * (10.4 - 0.3 * tier)
	var z := -5.95 + tier * 0.51 + (1.0 - cos(angle)) * (6.2 - tier * 0.42)
	var height := 2.95 + 0.47 * tier + cos(angle * 1.55 + tier * 0.16) * (0.53 + tier * 0.11)
	height += sin(angle * 2.12 + tier * 0.51) * 0.17
	return Vector3(x, height, z)


func _add_shaft(side: float, outer: bool) -> void:
	var beam := CylinderMesh.new()
	beam.height = 22.0
	beam.top_radius = 0.10
	beam.bottom_radius = 0.78 if outer else 0.93
	beam.radial_segments = 24
	beam.cap_bottom = false
	beam.cap_top = false
	var material := ShaderMaterial.new()
	material.shader = SHAFT
	material.render_priority = 2
	material.set_shader_parameter("shaft_tint", Color("8baaff") if side > 0.0 else Color("59d6d1"))
	var ray := _panel("Haze", beam, material)
	ray.scale = Vector3(0.80, 0.204, 0.77)
	ray.position = Vector3(side * (4.9 if outer else 3.03), 2.18, -4.28 if outer else -5.21)
	ray.rotation_degrees = Vector3(-12.0, 0.0, side * (20.0 if outer else -24.0))
	_haze.append(ray)


func drive(time: float, levels: PackedFloat32Array, impact: float, ink: float, wave: Vector4) -> void:
	wall_material.set_shader_parameter("T", time)
	wall_material.set_shader_parameter("bands", levels)
	wall_material.set_shader_parameter("impact", impact)
	wall_material.set_shader_parameter("ink_weight", ink)
	wall_material.set_shader_parameter("ink_wave", wave)
	_fixtures.set_shader_parameter("T", time)
	_fixtures.set_shader_parameter("bands", levels)
	_fixtures.set_shader_parameter("impact", impact)
	_fixtures.set_shader_parameter("ink_weight", ink)
	_fixtures.set_shader_parameter("ink_wave", wave)
	for i in _haze.size():
		var ray := _haze[i]
		var swing := -1.0 if i < 2 else 1.0
		ray.rotation.z = deg_to_rad(swing * (20.0 if i % 2 == 0 else -24.0)) + sin(time * 0.50 + i) * 0.12
		var wash := _lamp_wash(ray.position, wave, ink)
		var beam: ShaderMaterial = ray.material_override
		beam.set_shader_parameter("volume", (0.90 + impact * 0.29 + wash.y * 0.5) * (1.0 - wash.x * 0.42))
		var source := Color("8baaff") if i > 1 else Color("59d6d1")
		beam.set_shader_parameter("shaft_tint", source.lerp(Color("eed1a7") if i > 1 else Color("e9f1ff"), wash.x))
	for i in _moving_heads.size():
		var spot := _moving_heads[i]
		var side := 1.0 if i == 0 else -1.0
		spot.look_at(Vector3(side * (1.4 + sin(time * 0.74 + i) * 2.15), 0.03, 0.35 + cos(time * 0.55 + i) * 0.86))
		var wash := _lamp_wash(spot.position, wave, ink)
		spot.light_color = (Color("90e9ff") if i == 0 else Color("b59eff")).lerp(Color("ffdfb1"), wash.x)
		spot.light_energy = 1.62 + impact * 0.59 + wash.y * 2.2


func _lamp_wash(at: Vector3, wave: Vector4, ink: float) -> Vector2:
	if wave.w <= 0.0:
		return Vector2(ink, 0.0)
	var d := Vector2(at.x - wave.x, at.z - wave.y).length() + at.y * 0.78
	return Vector2(smoothstep(d, d + 1.18, wave.z), exp(-absf(d - wave.z) * 1.25)) * wave.w


func note_lights(packets: PackedVector4Array, seats: PackedVector4Array, colors: PackedVector4Array, combo: float) -> void:
	_fixtures.set_shader_parameter("note_packets", packets)
	_fixtures.set_shader_parameter("note_seats", seats)
	_fixtures.set_shader_parameter("note_colors", colors)
	_fixtures.set_shader_parameter("combo_flash", combo)


func _panel(label: String, mesh: Mesh, material: Material, parent: Node3D = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else self).add_child(node)
	return node


func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u: float, v: float) -> void:
	_vertex(tool, a, Vector2(u, 1.0))
	_vertex(tool, c, Vector2(u, 0.0))
	_vertex(tool, b, Vector2(v, 1.0))
	_vertex(tool, b, Vector2(v, 1.0))
	_vertex(tool, c, Vector2(u, 0.0))
	_vertex(tool, d, Vector2(v, 0.0))


func _vertex(tool: SurfaceTool, p: Vector3, uv: Vector2) -> void:
	tool.set_uv(uv)
	tool.add_vertex(p)


func _commit(tool: SurfaceTool) -> ArrayMesh:
	tool.generate_normals()
	tool.index()
	return tool.commit()
