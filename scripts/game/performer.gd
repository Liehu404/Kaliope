class_name Performer
extends Node3D
## 舞台上的一位乐手。骨架、控制器、乐器、追光和火花都在 scenes/band/*.tscn 里。
## 待机动画按歌曲拍数定位，所以舞步永远踩在拍上；命中时在 Play 播放器上叠一段打击动画，
## 两者通过控制器节点层级叠加。

const Palette := preload("res://scripts/core/g.gd")
const ROLE_TRACK := {"guitar": 0, "keys": 1, "bass": 2, "drummer": 3}
const BASE_BPM := 112.0
const STEP_FORWARD := 0.55
## 乐手之间按这个时间间隔限制火花，快速连音时不会糊成一片。
const SPARK_GAP := 0.07

@export_enum("guitar", "bass", "keys", "drummer") var role := "guitar"
@export var phase := 0.0

var energy := 0.0       # 起音后衰减的 0..1 能量
var featured := false   # 当前领奏，会向前站半步
var held := false       # 按住时保持亮度
var flash := 0.0        # 起音时身体整体闪亮，指数衰减
## 由 Stage 每帧写入。Performer 自己不读全局单例，生成工具才能在没有自动加载的环境里编译它。
var beat := 0.0
var bpm := BASE_BPM
var pulse := 0.0
var home := Vector3.ZERO
var home_yaw := 0.0

var _step := 0.0
var _last_play := -10.0
var _last_lane := -1
var _last_spark := -10.0
var _tom := 0
var _surfaces: Array[GeometryInstance3D] = []
@onready var _gesture_rig := get_node_or_null("Skeleton/IK")
var _beam_material: ShaderMaterial
var _beam_base := 0.0

@onready var _idle: AnimationPlayer = $Idle
@onready var _play: AnimationPlayer = $Play
@onready var _sparks: GPUParticles3D = $Sparks
@onready var _beam: MeshInstance3D = $Beam


func _ready() -> void:
	home = position
	home_yaw = rotation.y
	_idle.pause()
	_idle.play("groove")
	_idle.pause()
	var role_color: Color = Palette.TRACK_COLORS[ROLE_TRACK[role]]
	for mesh: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
		if mesh == _beam or mesh == _sparks or mesh == $Skeleton/Body:
			continue
		mesh.set_instance_shader_parameter("role_tint", role_color)
		_surfaces.append(mesh)
	_beam_material = _beam.material_override as ShaderMaterial
	_beam_base = float(_beam_material.get_shader_parameter("intensity"))


## 设置站位。Stage 在摆好乐手后调用一次。
func place(at: Vector3, yaw_degrees: float) -> void:
	home = at
	home_yaw = deg_to_rad(yaw_degrees)
	position = at
	rotation.y = home_yaw


## 舞台特效的起点跟随实际乐器和鼓件。
func marker(drum_piece := "") -> Vector3:
	match role:
		"guitar", "bass":
			return $Skeleton/InstrumentMount.to_global(Vector3(-0.09, 0.015, 0.45))
		"keys":
			return $Gear/Keys.to_global(Vector3(0.0, 1.00, 0.49))
		_:
			var next_tom := ["Head_tom1", "Head_tom2", "Head_floor"][(_tom + 1) % 3] as String
			var drum_names := {"crash": "Crash", "tom": next_tom, "hat": "HatTop", "kick": "KickHead"}
			var head_mesh: Node3D = $Gear.get_node(drum_names.get(drum_piece, "Head_snare"))
			var offset := Vector3(0.0, 0.035, 0.1 if drum_piece == "kick" else 0.04)
			return head_mesh.to_global(offset)


func head() -> Vector3:
	return to_global(Vector3(0.0, 1.55 if role != "drummer" else 1.30, 0.0))


## lane 是这一击在声部里的位置 0..3，velocity 是力度，direction 为 ±1，用于交替拨弦。
func play(lane: float, velocity: float, direction := 1.0) -> void:
	var v := clampf(velocity, 0.25, 1.0)
	energy = maxf(energy, v)
	flash = maxf(flash, 0.55 + 0.45 * v)
	var now := Time.get_ticks_msec() * 0.001
	var gap := now - _last_play
	var clip := _pick(int(lane), v, direction, gap)
	_last_play = now
	_last_lane = int(lane)
	if clip != "" and _play.has_animation(clip):
		_play.speed_scale = bpm / BASE_BPM
		var repeating := _play.current_animation == clip
		if _gesture_rig and _gesture_rig.has_method("begin_gesture"):
			_gesture_rig.begin_gesture()
		if repeating:
			_play.seek(0.0, true)
		else:
			_play.play(clip, 0.043)
	if now - _last_spark >= SPARK_GAP:
		_last_spark = now
		_sparks.amount_ratio = clampf(0.35 + 0.65 * v, 0.2, 1.0)
		_sparks.restart()


func _pick(lane: int, v: float, direction: float, gap: float) -> String:
	lane = clampi(lane, 0, 3)
	match role:
		"guitar", "bass":
			if v < 0.7:
				return "strum_down" if direction > 0.0 else "strum_up"
			# 乐句的第一下很重，用大幅度的一扫。
			if v >= 0.99 and gap > 1.0:
				return "power"
			return "note_%d" % lane
		"keys":
			if v < 0.7:
				return "chord"
			if gap < 0.14 and lane > _last_lane and _last_lane >= 0:
				return "run"
			return "note_%d" % lane
		_:
			match lane:
				0:
					return "crash"
				1:
					_tom = (_tom + 1) % 3
					return ["tom1", "tom2", "floor"][_tom]
				2:
					return "snare" if v >= 0.7 else "hat"
				_:
					return "kick"


func _process(dt: float) -> void:
	energy = maxf(0.34 if held else 0.0, energy * exp(-dt * 3.2))
	flash = maxf(0.0, flash - dt * 3.2)
	_step = lerpf(_step, 1.0 if featured else 0.0, 1.0 - exp(-dt * 3.0))
	position = home + Vector3(0.0, 0.0, (0.0 if role == "drummer" else STEP_FORWARD) * _step)
	# 待机动画按拍数定位：八拍一圈，导入的歌速度不同也踩得上。
	var length := _idle.current_animation_length
	if length > 0.0:
		_idle.seek(fposmod(beat + phase, 8.0) / 8.0 * length, true)
	var glow := flash * 0.9 + (0.18 if featured else 0.0) + energy * 0.15
	for mesh in _surfaces:
		mesh.set_instance_shader_parameter("flash", clampf(glow, 0.0, 1.0))
	if _beam_material != null:
		var level := _beam_base * (0.55 + 0.9 * energy + (0.7 if featured else 0.0) + pulse * 0.12)
		_beam_material.set_shader_parameter("intensity", level)
