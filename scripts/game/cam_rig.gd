class_name CamRig
extends Node3D
## 相机：按视图切位姿，拍点推 FOV，命中震屏，段落里缓慢摇摆。位姿用指数平滑，所以视图切换自带 1 小节左右的运镜。

const POSES := {
	"panel": {"pos": Vector3(0, 1.95, 9.8), "look": Vector3(0, 1.8, 0), "fov": 38.0, "up": Vector3.UP},
	"solo": {"pos": Vector3(0, 1.9, 8.4), "look": Vector3(0, 1.8, 0), "fov": 38.0, "up": Vector3.UP},
	"stage": {"pos": Vector3(0, 2.7, 10.6), "look": Vector3(0, 1.7, 0), "fov": 45.0, "up": Vector3.UP},
	"map": {"pos": Vector3(0, 13.5, 3.2), "look": Vector3(0, 0, 0.3), "fov": 42.0, "up": Vector3(0, 0, -1)},
	"title": {"pos": Vector3(-0.9, 2.32, 10.1), "look": Vector3(0, 1.92, -0.6), "fov": 35.5, "up": Vector3.UP},
	"results": {"pos": Vector3(0, 2.3, 10.5), "look": Vector3(0, 2.0, 0), "fov": 42.0, "up": Vector3.UP},
	# 标谱器用：仰头看天，整个 3D 舞台被视锥裁掉，底色由 ambient 给
	"blank": {"pos": Vector3(0, 1.0, 0), "look": Vector3(0, 60, 0), "fov": 40.0, "up": Vector3.UP},
}

var subject: Node3D
var live := false
var cam: Camera3D
var view := "title"
var sway := 1.0                 # 0 关闭摇摆（校准页用）
var _pos := Vector3.ZERO
var _look := Vector3.ZERO
var _fov := 40.0
var _up := Vector3.UP
var _t := 0.0
var _kick := 0.0                # 额外 FOV 冲击，命中时用
var _roll := 0.0


func _ready() -> void:
	cam = Camera3D.new()
	cam.current = true
	cam.near = 0.2
	cam.far = 120.0
	add_child(cam)
	var p: Dictionary = POSES["title"]
	_pos = p["pos"]; _look = p["look"]; _fov = p["fov"]; _up = p["up"]
	_apply(0.0)


func set_view(v: String, snap: bool = false) -> void:
	if not POSES.has(v):
		return
	view = v
	if snap:
		var p: Dictionary = POSES[v]
		_pos = p["pos"]; _look = p["look"]; _fov = p["fov"]; _up = p["up"]


func kick(v: float) -> void:
	_kick = maxf(_kick, v)


func _process(dt: float) -> void:
	if _bus("G").editor_covering:
		return
	_t += dt
	var p: Dictionary = POSES[view]
	if live and is_instance_valid(subject):
		var center := subject.global_position
		var bars: float = _bus("Clock").beat / 4.0
		var travel := 0.5 + 0.5 * sin(bars * PI / 4.0)
		var orbit := sin(bars * PI / 8.0 + 0.9)
		var wide: float = 1.0 if _bus("Clock").cur_view in ["stage","map"] else 0.0
		var distance := 5.4 + travel * 1.65 + wide * 2.8
		var look := center.lerp(Vector3(0,0,0), wide * 0.58)
		p = {"pos":center + Vector3(orbit*1.62 + wide*.55, 1.32 + travel*.65 + wide*1.1, distance),
			"look":look + Vector3(0.05,1.68 + wide*.16,0.10), "fov":38.0 + wide*1.5, "up":Vector3.UP}
		if subject.name == "drummer":
			# Photograph the raised kit from its open flank, above the front line.
			p["pos"] = center + Vector3(3.5+0.65*orbit, 2.78+travel*.44, 3.85+travel*.63+wide)
			p["look"] = center + Vector3(0,1.68,0.37)
		elif subject.name in ["keys","bass"]:
			var flank := 1.0 if subject.name == "keys" else -1.0
			p["pos"] = center + Vector3(flank*(1.3+0.7*orbit),1.85+travel*.51,4.65+travel*1.42+wide)
	var k := 1.0 - exp(-dt * (1.5 if live else 2.1))
	_pos = _pos.lerp(p["pos"], k)
	_look = _look.lerp(p["look"], k)
	_fov = lerpf(_fov, p["fov"], k)
	_up = _up.lerp(p["up"], k).normalized()
	_kick = maxf(0.0, _kick - dt * 6.0)
	_apply(dt)


func _bus(n: String) -> Node:
	return get_node_or_null("/root/" + n)


func _apply(_dt: float) -> void:
	var sh: float = _bus("G").shake
	var off: Vector3 = Vector3(sin(_t * 41.0), cos(_t * 37.0), 0.0) * sh * 0.07
	var swing := Vector3(sin(_t * 0.31) * 0.35, sin(_t * 0.23) * 0.12, 0.0) * sway
	if view == "map":
		swing *= 0.2
	cam.global_position = _pos + swing + off
	cam.look_at(_look + off * 0.5, _up)
	var tgt_roll := sin(_t * 0.2) * 0.012 * sway + (0.015 if view == "stage" else 0.0)
	_roll = lerpf(_roll, tgt_roll, 0.05)
	cam.rotate_object_local(Vector3.BACK, _roll + sin(_t * 53.0) * sh * 0.01)
	cam.fov = _fov - _bus("G").beat_pulse * 0.44 - _kick * 1.4
	# The score occupies the right half of the screen. Compose the musician
	# into the left of the same camera instead of covering the close-up.
	var viewport_size := get_viewport().get_visible_rect().size
	var half_width := _pos.distance_to(_look)*tan(deg_to_rad(cam.fov*.5))*viewport_size.aspect()
	var offset := half_width*.56 if live else 0.0
	cam.h_offset = lerpf(cam.h_offset,offset,1.0-exp(-_dt*4.2))


## 屏幕点 → 面板平面（z=0）上的世界坐标。射线与平面平行时返回 null。
func screen_to_plane(sp: Vector2, plane_z: float = 0.0) -> Variant:
	var o := cam.project_ray_origin(sp)
	var d := cam.project_ray_normal(sp)
	if absf(d.z) < 0.0001:
		return null
	var s := (plane_z - o.z) / d.z
	return o + d * s


## 屏幕点 → 地面（y=0）上的世界坐标，地图视图用。
func screen_to_floor(sp: Vector2) -> Variant:
	var o := cam.project_ray_origin(sp)
	var d := cam.project_ray_normal(sp)
	if absf(d.y) < 0.0001:
		return null
	return o + d * (-o.y / d.y)
