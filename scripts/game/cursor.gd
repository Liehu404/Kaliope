class_name Cursor
extends Node3D
## 玩家光标：玩家形状的卡通体，带拖尾（速度越快越长）。未激活时暗淡、缩小。
## 同时画一个“握把灯带”小圈，随命中亮起，用来在屏幕上表示握把的灯和马达。

const TRAIL_N := 16

var player: Player
var body: MeshInstance3D
var body_mat: ShaderMaterial
var led: MeshInstance3D
var led_mat: StandardMaterial3D
var trail: MeshInstance3D
var trail_im: ImmediateMesh
var trail_mat: StandardMaterial3D
var ghost := false               # 示范手
var base_scale := 1.0
var _hist: Array[Vector3] = []
var _act := 1.0
var _hit := 0.0                  # 命中亮度
var _buzz := 0.0                 # 马达抖动


func setup(p: Player, is_ghost: bool = false) -> void:
	player = p
	ghost = is_ghost
	body_mat = Mat.toon(p.color, -1, 2.5, true)
	body_mat.set_shader_parameter("rim_amount", 0.0)
	if ghost:
		body_mat.set_shader_parameter("ghost", 0.5)
	body = Mat.mesh(self, Geo.shape_mesh(p.shape, 0.2, 0.12), body_mat)
	led_mat = Mat.flat(Color(p.color.r, p.color.g, p.color.b, 0.0), 1.6, true)
	led = Mat.mesh(self, Geo.ring(0.34, 0.31), led_mat)
	led.rotation.x = PI * 0.5
	trail_im = ImmediateMesh.new()
	trail_mat = Mat.flat(Color.WHITE, 1.0, true)
	trail_mat.vertex_color_use_as_albedo = true
	trail = MeshInstance3D.new()
	trail.mesh = trail_im
	trail.material_override = trail_mat
	trail.top_level = true
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trail)


func pulse_hit(strength: float = 1.0) -> void:
	_hit = strength
	_buzz = 0.4 * strength


func _process(dt: float) -> void:
	var target_a := 1.0 if (player.active or ghost) else 0.0
	_act = lerpf(_act, target_a, 1.0 - exp(-dt * 12.0))
	_hit = maxf(0.0, _hit - dt * 3.0)
	_buzz = maxf(0.0, _buzz - dt * 2.5)
	var s := base_scale * lerpf(0.55, 1.0, _act) * (1.0 + _hit * 0.35)
	scale = Vector3.ONE * s
	body.rotation.z = sin(Clock.t * 30.0) * _buzz * 0.5
	body_mat.set_shader_parameter("boost", lerpf(0.45, 1.0, _act))
	var idle := 0.25 + 0.15 * sin(Clock.t * 2.4 + player.id)     # 待命：缓慢呼吸
	var l := maxf(idle * _act * 0.5, _hit)
	led_mat.albedo_color = Color(player.color.r * 1.6, player.color.g * 1.6, player.color.b * 1.6, l)
	_hist.push_front(global_position)
	if _hist.size() > TRAIL_N:
		_hist.pop_back()
	_draw_trail()


func _draw_trail() -> void:
	trail_im.clear_surfaces()
	var n := _hist.size()
	var speed := player.vel.length()
	var len_k := clampf(speed / 6.0, 0.0, 1.0)
	var use := int(lerpf(2.0, float(n), len_k))
	if use < 3 or _act < 0.2:
		return
	trail_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in use:
		var k := 1.0 - float(i) / use
		var p := _hist[i] + Vector3(0, 0, -0.02)
		var dir := (_hist[maxi(i - 1, 0)] - _hist[mini(i + 1, n - 1)])
		var side := Vector3(-dir.y, dir.x, 0.0).normalized() * 0.14 * k * (0.5 + len_k)
		var c := Color(player.color.r, player.color.g, player.color.b, k * 0.55 * _act)
		trail_im.surface_set_color(c)
		trail_im.surface_add_vertex(p + side)
		trail_im.surface_set_color(c)
		trail_im.surface_add_vertex(p - side)
	trail_im.surface_end()
