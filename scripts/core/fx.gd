extends Node3D
## 特效：碎片粒子（一个 MultiMesh 画完）和扩散光环。碎片面向 +Z，带自旋，所以面板视图里看起来是飞散的纸片。

const MAX := 900
const RING_SHADER := preload("res://shaders/ring.gdshader")

var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _ps: Array = []          # {p, v, life, max, size, col, spin, rot, drag, grav}
var _quad: ArrayMesh
var _ring_mesh: QuadMesh
var flat := false            # 地图视图时碎片躺平


func _ready() -> void:
	process_priority = 5
	_quad = _make_shard()
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = _quad
	_mm.instance_count = MAX
	_mm.visible_instance_count = 0
	_mmi = MultiMeshInstance3D.new()
	_mmi.multimesh = _mm
	_mmi.material_override = Mat.flat(Color.WHITE, 1.0, true)
	(_mmi.material_override as StandardMaterial3D).vertex_color_use_as_albedo = true
	_mmi.extra_cull_margin = 100.0
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mmi)
	_ring_mesh = QuadMesh.new()
	_ring_mesh.size = Vector2.ONE


func _make_shard() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v := [Vector3(0, 0.5, 0), Vector3(0.28, 0, 0), Vector3(0, -0.5, 0), Vector3(-0.28, 0, 0)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.BACK)
		st.add_vertex(v[i])
	return st.commit()


## 一团碎片。col 为基色，n 为数量，speed 为初速。
func burst(pos: Vector3, col: Color, n: int = 14, speed: float = 4.0, size: float = 0.16, life: float = 0.7) -> void:
	for i in n:
		if _ps.size() >= MAX:
			return
		var a := randf() * TAU
		var s := speed * randf_range(0.35, 1.0)
		var c := col.lerp(Color.WHITE, randf() * 0.35)
		_ps.append({"p": pos, "v": Vector3(cos(a) * s, sin(a) * s, randf_range(-0.5, 1.0)),
			"life": 0.0, "max": life * randf_range(0.6, 1.2), "size": size * randf_range(0.5, 1.3),
			"col": c, "spin": randf_range(-12, 12), "rot": randf() * TAU, "drag": 3.2, "grav": -3.0})


## 向上飘的小光点（舞台背景、观众欢呼用）
func rise(pos: Vector3, col: Color, n: int = 6, spread: float = 2.0) -> void:
	for i in n:
		if _ps.size() >= MAX:
			return
		_ps.append({"p": pos + Vector3(randf_range(-spread, spread), 0, randf_range(-0.5, 0.5)),
			"v": Vector3(randf_range(-0.2, 0.2), randf_range(1.0, 2.8), 0), "life": 0.0,
			"max": randf_range(1.2, 2.2), "size": randf_range(0.05, 0.12), "col": col,
			"spin": randf_range(-3, 3), "rot": randf() * TAU, "drag": 0.2, "grav": 0.0})


## 扩散光环。w 为线宽（占光环直径的比例）。
func ring(pos: Vector3, col: Color, radius: float = 1.0, dur: float = 0.45, w: float = 0.03) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _ring_mesh
	var m := ShaderMaterial.new()
	m.shader = RING_SHADER
	m.set_shader_parameter("color", col)
	m.set_shader_parameter("w", w)
	m.set_shader_parameter("r", 0.1)
	m.set_shader_parameter("boost", 1.6)
	mi.material_override = m
	mi.position = pos
	mi.scale = Vector3(radius * 2.0, radius * 2.0, 1.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if flat:
		mi.rotation.x = -PI / 2.0
	add_child(mi)
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(v): m.set_shader_parameter("r", v), 0.08, 0.48, dur).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_method(func(v): m.set_shader_parameter("alpha", v), 1.0, 0.0, dur).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


func _process(dt: float) -> void:
	var alive: Array = []
	for q in _ps:
		q["life"] += dt
		if q["life"] < q["max"]:
			var v: Vector3 = q["v"]
			v *= exp(-q["drag"] * dt)
			v.y += q["grav"] * dt
			q["v"] = v
			q["p"] += v * dt
			q["rot"] += q["spin"] * dt
			alive.append(q)
	_ps = alive
	var n := _ps.size()
	_mm.visible_instance_count = n
	for i in n:
		var q: Dictionary = _ps[i]
		var k: float = q["life"] / q["max"]
		var sc: float = q["size"] * (1.0 - k * k)
		var b := Basis(Vector3.BACK, q["rot"]).scaled(Vector3(sc, sc, sc))
		if flat:
			b = Basis(Vector3.RIGHT, -PI / 2.0) * b
		_mm.set_instance_transform(i, Transform3D(b, q["p"]))
		var c: Color = q["col"]
		c.a = 1.0 - k
		_mm.set_instance_color(i, c)
