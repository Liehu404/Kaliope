class_name CamRig
extends Node3D
## 相机：按视图切位姿，拍点推 FOV，命中震屏，段落里缓慢摇摆。位姿用指数平滑，所以视图切换自带 1 小节左右的运镜。

const Member := preload("res://scripts/game/band_member.gd")

@export_group("Live Framing")
@export var live_offset := Vector3(0, 1.32, 5.4)
@export var drum_offset := Vector3(3.5, 2.78, 3.85)
@export var side_offset := Vector3(1.3, 1.85, 4.65)
@export var look_offset := Vector3(0.05, 1.68, 0.10)
@export var drum_look_offset := Vector3(0, 1.68, 0.37)
@export var live_fov := 38.0
@export var score_offset := 0.56
@export var sway := 1.0

@onready var cam: Camera3D = $Camera
@onready var _views: Node3D = $Views

var subject: Node3D
var live := false
var view := "title"
var _pos := Vector3.ZERO
var _look := Vector3.ZERO
var _fov := 40.0
var _up := Vector3.UP
var _t := 0.0
var _kick := 0.0                # 额外 FOV 冲击，命中时用
var _roll := 0.0


func _ready() -> void:
	set_view("title", true)
	_apply(0.0)


func _pose(name: String) -> Camera3D:
	return _views.get_node_or_null(name.capitalize())


func _view_up(name: String) -> Vector3:
	return _views.global_basis * (Vector3.FORWARD if name == "map" else Vector3.UP)


func set_view(v: String, snap: bool = false) -> void:
	var pose := _pose(v)
	if pose == null:
		return
	view = v
	if snap:
		_pos = pose.global_position
		_look = pose.get_node("Target").global_position
		_fov = pose.fov
		_up = _view_up(v)


func kick(v: float) -> void:
	_kick = maxf(_kick, v)


func _process(dt: float) -> void:
	_t += dt
	var pose := _pose(view)
	var pos := pose.global_position
	var look: Vector3 = pose.get_node("Target").global_position
	var fov := pose.fov
	var up := _view_up(view)
	if live and is_instance_valid(subject):
		var center := subject.global_position
		var bars := Clock.beat / 4.0
		var travel := 0.5 + 0.5 * sin(bars * PI / 4.0)
		var orbit := sin(bars * PI / 8.0 + 0.9)
		var wide := 1.0 if Clock.cur_view in ["stage","map"] else 0.0
		var distance := travel * 1.65 + wide * 2.8
		pos = center + live_offset + Vector3(orbit * 1.62 + wide * .55, travel * .65 + wide * 1.1, distance)
		look = center.lerp(Vector3.ZERO, wide * .58) + look_offset + Vector3.UP * wide * .16
		fov = live_fov + wide * 1.5
		up = Vector3.UP
		var role: String = subject.role if subject is Member else subject.name
		if role == "drummer":
			pos = center + drum_offset + Vector3(.65 * orbit, travel * .44, travel * .63 + wide)
			look = center + drum_look_offset
		elif role in ["keys", "bass"]:
			var flank := 1.0 if role == "keys" else -1.0
			pos = center + Vector3(flank * (side_offset.x + .7 * orbit), side_offset.y + travel * .51, side_offset.z + travel * 1.42 + wide)
	var k := 1.0 - exp(-dt * (1.5 if live else 2.1))
	_pos = _pos.lerp(pos, k)
	_look = _look.lerp(look, k)
	_fov = lerpf(_fov, fov, k)
	_up = _up.lerp(up, k).normalized()
	_kick = maxf(0.0, _kick - dt * 6.0)
	_apply(dt)


func _apply(_dt: float) -> void:
	var sh := G.shake
	var off := Vector3(sin(_t * 41.0), cos(_t * 37.0), 0.0) * sh * 0.07
	var swing := Vector3(sin(_t * 0.31) * 0.35, sin(_t * 0.23) * 0.12, 0.0) * sway
	if view == "map":
		swing *= 0.2
	cam.global_position = _pos + swing + off
	cam.look_at(_look + off * 0.5, _up)
	var tgt_roll := sin(_t * 0.2) * 0.012 * sway + (0.015 if view == "stage" else 0.0)
	_roll = lerpf(_roll, tgt_roll, 0.05)
	cam.rotate_object_local(Vector3.BACK, _roll + sin(_t * 53.0) * sh * 0.01)
	cam.fov = _fov - G.beat_pulse * 0.44 - _kick * 1.4
	# The score occupies the right half of the screen. Compose the musician
	# into the left of the same camera instead of covering the close-up.
	var viewport_size := get_viewport().get_visible_rect().size
	var half_width := _pos.distance_to(_look)*tan(deg_to_rad(cam.fov*.5))*viewport_size.aspect()
	var offset := half_width * score_offset if live else 0.0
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
