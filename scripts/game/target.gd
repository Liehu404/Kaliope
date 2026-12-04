class_name Target
extends Node3D
## 目标球加收缩圈（设计文档 4.6）。形状表示动作：
## ball 圆球=挥/按/敲，sweep 横条加箭头=划过，dbl 双箭头=开合，long 长条=持续，down 向下箭头=砸。
## 圈在 approach 秒内匀速收缩，贴住球边的那一刻就是拍点。没打到时圈继续缩进球里，球淡出，不闪红。

const RING_SHADER := preload("res://shaders/ring.gdshader")
const R_START := 0.47

var ev: Dictionary = {}
var t_hit := 0.0
var approach := 1.07
var kind := "ball"
var radius := 0.28
var length := 0.0
var dur := 0.0
var dir := 1.0
var vert := false
var col := Color.WHITE
var practice := false
var state := "wait"          # wait | hit | holding | miss
var data: Dictionary = {}
var emph := 1.0              # 离拍点最近的最大最亮，后面的依次变小变淡
var hold_ok := 0.0
var dev_ms := 0.0

var _body: Node3D
var _mat: ShaderMaterial
var _ring: MeshInstance3D
var _rm: ShaderMaterial
var _halo_m: ShaderMaterial
var _dot: MeshInstance3D
var _r_end := 0.2
var _settle_at := -1.0
var _flash := 0.0
var _alpha := 1.0


func setup(spec: Dictionary, color: Color, hit_time: float, appr: float, event: Dictionary) -> void:
	ev = event
	t_hit = hit_time
	approach = appr
	col = color
	kind = spec.get("kind", "ball")
	radius = spec.get("radius", 0.28)
	length = spec.get("length", 0.0)
	dur = spec.get("dur", 0.0)
	dir = spec.get("dir", 1.0)
	vert = spec.get("vertical", false)
	data = spec.get("data", {})
	practice = spec.get("practice", false)
	var p: Vector2 = spec.get("pos", Vector2.ZERO)
	position = Vector3(p.x, p.y, 0.3)
	_build()


func _build() -> void:
	_body = Node3D.new()
	add_child(_body)
	_mat = Mat.toon(col, -1, 2.5, true)
	var r := radius
	match kind:
		"sweep":
			Mat.mesh(_body, Geo.slab(length, r * 0.55, 0.1, 0.0), _mat, Vector3(dir * length * 0.5, 0, 0))
			var head := Mat.mesh(_body, Geo.prism(3, r * 0.95, 0.1), _mat, Vector3(dir * (length + r * 0.3), 0, 0))
			head.rotation.z = -dir * PI / 2.0 + PI
			Mat.mesh(_body, Geo.disc(r * 0.8, 0.12), _mat)
		"dbl":
			Mat.mesh(_body, Geo.disc(r * 0.8, 0.12), _mat)
			for s in [-1.0, 1.0]:
				var a := Mat.mesh(_body, Geo.prism(3, r * 0.62, 0.1), _mat, Vector3(s * r * 1.15, 0, 0))
				a.rotation.z = -s * PI / 2.0 + PI
		"long":
			Mat.mesh(_body, Geo.slab(length, r * 0.7, 0.1, 0.0), _mat, Vector3(dir * length * 0.5, 0, 0))
			Mat.mesh(_body, Geo.disc(r, 0.12), _mat)
			_dot = Mat.mesh(self, Geo.disc(r * 0.42, 0.14), Mat.flat(Color.WHITE, 1.3), Vector3(0, 0, 0.12))
			_dot.visible = false
		"down":
			Mat.mesh(_body, Geo.slab(r * 0.9, r * 1.5, 0.1, 0.0), _mat, Vector3(0, r * 0.9, 0))
			var h := Mat.mesh(_body, Geo.prism(3, r * 1.25, 0.1), _mat, Vector3(0, -r * 0.35, 0))
			h.rotation.z = 0.0
		_:
			Mat.mesh(_body, Geo.disc(r, 0.12), _mat)
	if vert:
		_body.rotation.z = PI / 2.0
	var s := radius * 2.0 * 3.0
	var quad := QuadMesh.new()
	quad.size = Vector2(s, s)
	_r_end = radius / s * 1.2
	_rm = ShaderMaterial.new()
	_rm.shader = RING_SHADER
	_rm.set_shader_parameter("color", col.lerp(Color.WHITE, 0.35))
	_rm.set_shader_parameter("w", 0.016)
	_rm.set_shader_parameter("boost", 1.35)
	_ring = Mat.mesh(self, quad, _rm, Vector3(0, 0, 0.05))
	_ring.layers = 1
	if practice:
		var hq := QuadMesh.new()
		hq.size = Vector2(radius * 3.6, radius * 3.6)
		_halo_m = ShaderMaterial.new()
		_halo_m.shader = RING_SHADER
		_halo_m.set_shader_parameter("color", Color(1, 1, 1, 0.55))
		_halo_m.set_shader_parameter("r", 0.46)
		_halo_m.set_shader_parameter("w", 0.02)
		_halo_m.set_shader_parameter("dash", 12.0)
		Mat.mesh(self, hq, _halo_m, Vector3(0, 0, 0.02))
	_body.scale = Vector3.ZERO


func tick(now: float) -> void:
	var k := (t_hit - now) / approach
	var pop := clampf((now - (t_hit - approach)) / 0.2, 0.0, 1.0)
	var back := 1.0 + 1.7 * pow(pop - 1.0, 3.0) + 0.7 * pow(pop - 1.0, 2.0)
	if state == "wait":
		_rm.set_shader_parameter("r", maxf(_r_end + (R_START - _r_end) * clampf(k, -0.9, 1.0), 0.012))
		_alpha = pop * lerpf(0.4, 1.0, emph)
		_body.scale = Vector3.ONE * back * lerpf(0.66, 1.0, emph)
		if now > t_hit + 0.3:
			state = "miss"
			_settle_at = now
	elif state == "miss":
		var f := clampf((now - _settle_at) / 0.3, 0.0, 1.0)
		_rm.set_shader_parameter("r", maxf(_r_end + (R_START - _r_end) * k, 0.012))
		_alpha = (1.0 - f) * 0.7
		_body.scale = Vector3.ONE * (1.0 - f * 0.3)
		if f >= 1.0:
			queue_free()
			return
	elif state == "hit" or state == "holding":
		var f2 := clampf((now - _settle_at) / 0.25, 0.0, 1.0)
		_flash = maxf(0.0, _flash - 0.1)
		if state == "hit":
			_alpha = 1.0 - maxf(0.0, (now - _settle_at - 0.15) / 0.2)
			_body.scale = Vector3.ONE * (1.0 + 0.35 * (1.0 - f2) - 0.4 * f2)
			if now - _settle_at > 0.36:
				queue_free()
				return
		else:
			_alpha = 1.0
			_body.scale = Vector3.ONE
			_update_dot(now)
	_rm.set_shader_parameter("alpha", _alpha)
	_mat.set_shader_parameter("flash", _flash)
	_mat.set_shader_parameter("pulse", 0.0)
	if _halo_m:
		_halo_m.set_shader_parameter("alpha", _alpha)


func _update_dot(now: float) -> void:
	if _dot == null:
		return
	var f := clampf((now - t_hit) / maxf(dur, 0.01), 0.0, 1.0)
	_dot.visible = true
	_dot.position = Vector3(dir * length * f, 0, 0.12)
	if now > t_hit + dur + 0.05:
		queue_free()


## 命中：圈定格。偏早圈还没合上，球外留缺口；偏晚圈已合进球里，泛出涟漪。
func settle(res: Dictionary, now: float) -> void:
	_settle_at = now
	_flash = 1.0
	state = "holding" if kind == "long" else "hit"
	var tier: String = res.get("tier", "normal")
	var early: bool = res.get("early", false)
	var cur: float = _rm.get_shader_parameter("r")
	if tier == "perfect":
		_rm.set_shader_parameter("r", _r_end)
		_rm.set_shader_parameter("color", G.GOLD)
	elif early:
		_rm.set_shader_parameter("r", maxf(cur, _r_end + 0.02))
		_rm.set_shader_parameter("gap", clampf(0.1 + absf(res.get("dev", 0.0)) / 1000.0, 0.1, 0.3))
	else:
		_rm.set_shader_parameter("r", _r_end)
		_rm.set_shader_parameter("ripple", 1.0)
	if kind == "long":
		_rm.set_shader_parameter("r", _r_end)


func finish() -> void:
	if state == "holding":
		state = "hit"
		_settle_at = Clock.t - 0.1
