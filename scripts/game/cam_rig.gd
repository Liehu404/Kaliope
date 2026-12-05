class_name CamRig
extends Node
## 舞台镜头。机位由 data/camera_cues.json 按小节编排：每个镜头是一段环绕、推拉或升降，
## 到了下一个镜头时不硬切，而是在两个姿态之间用缓动连续过渡，所以画面始终在运动。
## 在镜头之上叠加三层小动作：拍点推近、起音时的冲击、手持式的缓慢呼吸。

const CUES := preload("res://data/camera_cues.json")
## 镜头之间的过渡时长（拍）。
const BLEND_BEATS := 2.0
const BLEND_BEATS_MAX := 4.0
## 演奏时把主体抬到画面上半部，给底部的轨道让位；标题和结算页反过来压低，给字标让位。占画面高度的比例。
const LIVE_LIFT := 0.18
const TITLE_LIFT := -0.02
## 全景镜头里领奏的乐手把画面轻轻拉向自己的程度。
const FOLLOW := 0.2

@export var title_center := Vector3(0.0, 0.0, -0.4)

var camera: Camera3D
var members := {}:                # 由 Stage 写入，角色名 → Performer
	set(value):
		members = value
		_band_at = _band_center()
var subject: Performer
var live := false
var view := "title"
var live_amount := 0.0            # 0 标题或结算，1 演奏
var az := 0.0                     # 当前方位角（度），供背景视差使用
var el := 8.0
var distance := 10.0
var shot := ""                    # 当前镜头名，测试和调试用
var shots_played := 0

var _t := 0.0
var _kick := 0.0
var _shot: Dictionary = {}
var _shot_start := 0.0            # 镜头开始的歌曲拍
var _shot_beats := 8.0
var _blend := 1.0
var _blend_beats := BLEND_BEATS
var _from := {}
var _pose := {}
var _subject_at := Vector3.ZERO
var _band_at := Vector3.ZERO
var _chorus_at := INF
var _chorus_length := 1.2
var _chorus_side := 1.0


func _ready() -> void:
	camera = $Camera
	Clock.bar_started.connect(_on_bar)
	set_view("title", true)


func set_view(v: String, snap: bool = false) -> void:
	view = v
	_chorus_at = INF
	if v == "stage":
		_pick_for_bar(maxi(1, Clock.bar), true)
	else:
		_start_shot(CUES.data.shots[CUES.data.views.get(v, "title_drift")], v, true, snap)
	if snap:
		live_amount = 1.0 if v == "stage" else 0.0
	_update(0.0, snap)


func kick(v: float) -> void:
	_kick = maxf(_kick, v)


func chorus_hit(travel_seconds: float) -> void:
	if not live:
		return
	_chorus_at = 0.0
	_chorus_length = clampf(travel_seconds * 1.47, 0.58, 1.42)
	_chorus_side = -_chorus_side


func _on_bar(bar: int) -> void:
	if live and view == "stage":
		_pick_for_bar(bar, false)


## 找到这一小节该用的镜头表和它的第几次切换，只在切换点上换镜头。
func _pick_for_bar(bar: int, force: bool) -> void:
	var entry: Dictionary
	var local := bar
	if Clock.song.has("sections"):
		for e: Dictionary in CUES.data.bars:
			if int(e.bar) > bar:
				break
			entry = e
		local = bar - int(entry.bar)
	else:
		entry = CUES.data.fallback
		local = bar - 1
	var every := maxi(1, int(entry.every))
	var names: Array = entry.shots
	var step := local / every
	if not force and local % every != 0:
		return
	var name: String = names[step % names.size()]
	var first := bar - local % every
	_shot_start = float(first - 1) * 4.0
	_shot_beats = every * 4.0
	if first <= 1:
		# 第一个镜头从倒数的第一拍开始，落到第一小节时刚好走完前半。
		_shot_start -= Clock.lead
		_shot_beats += Clock.lead
	_start_shot(CUES.data.shots[name], name, force, bool(CUES.data.shots[name].get("cut", false)))


func _start_shot(data: Dictionary, name: String, force: bool, cut: bool) -> void:
	if name == shot and not force:
		return
	_from = _pose.duplicate()
	_shot = data
	shot = name
	shots_played += 1
	_blend = 1.0 if cut or _from.is_empty() else 0.0
	_blend_beats = BLEND_BEATS
	if _blend < 1.0:
		# 机位挪得远或转得多就拉长过渡，让最快的一刻也不超过约 6 米每秒。
		var to := _evaluate(data, 0.0)
		var travel := _eye(_from).distance_to(_eye(to))
		var turn := maxf(absf(to.az - _from.az), absf(to.el - _from.el))
		_blend_beats = clampf(maxf(travel / 2.5, turn / 16.0), BLEND_BEATS, BLEND_BEATS_MAX)


func _eye(pose: Dictionary) -> Vector3:
	var a := deg_to_rad(pose.az)
	var e := deg_to_rad(pose.el)
	return pose.target + Vector3(sin(a) * cos(e), sin(e), cos(a) * cos(e)) * pose.dist


func _band_center() -> Vector3:
	if members.is_empty():
		return title_center
	var sum := Vector3.ZERO
	for m: Performer in members.values():
		sum += m.home
	return sum / members.size()


func _target_for(spec: String) -> Vector3:
	match spec:
		"subject":
			return _subject_at
		"guitar", "bass", "keys", "drummer":
			if members.has(spec):
				return members[spec].position
	var follow := _subject_at - _band_at if live else Vector3.ZERO
	return _band_at + follow * FOLLOW


func _range(data: Dictionary, key: String, u: float, fallback: float) -> float:
	var v: Variant = data.get(key, fallback)
	if v is Array:
		return lerpf(float(v[0]), float(v[1]), u)
	return float(v)


## 镜头在进度 u 处的姿态。
func _evaluate(data: Dictionary, u: float) -> Dictionary:
	var e := lerpf(u, u * u * (3.0 - 2.0 * u), 0.55)
	var target := _target_for(str(data.get("target", "band")))
	target.y = float(data.get("h", 1.0))
	target.x += _range(data, "dx", e, 0.0)
	return {
		"target": target, "az": _range(data, "az", e, 0.0), "el": _range(data, "el", e, 8.0),
		"dist": _range(data, "dist", e, 9.0), "fov": _range(data, "fov", e, 36.0),
		"roll": _range(data, "roll", e, 0.0),
	}


func _mix(a: Dictionary, b: Dictionary, k: float) -> Dictionary:
	var out := {}
	for key: String in b:
		out[key] = a[key].lerp(b[key], k) if b[key] is Vector3 else lerpf(a[key], b[key], k)
	return out


func _process(dt: float) -> void:
	if G.editor_covering:
		return
	_t += dt
	_chorus_at += dt
	_update(dt)


func _update(dt: float, snap := false) -> void:
	if camera == null:
		return
	var smooth := 1.0 - exp(-dt * 3.0)
	_band_at = _band_at.lerp(_band_center(), 1.0 if dt == 0.0 else smooth)
	var watched := subject.position if is_instance_valid(subject) else _band_at
	_subject_at = _subject_at.lerp(watched, 1.0 if dt == 0.0 or _subject_at == Vector3.ZERO else 1.0 - exp(-dt * 4.0))
	# 换视图时 dt 为 0：构图偏移（live_amount）必须继续平滑追过去，否则镜头会在切换那一帧弹一下。
	live_amount = lerpf(live_amount, 1.0 if view == "stage" else 0.0, 1.0 if snap else 1.0 - exp(-dt * 2.0))
	_kick = maxf(0.0, _kick - dt * 5.0)
	var u: float
	if _shot.has("period"):
		u = 0.5 - 0.5 * cos(TAU * _t / float(_shot.period))
	else:
		u = clampf((Clock.beat - _shot_start) / _shot_beats, 0.0, 1.0)
	var pose := _evaluate(_shot, u)
	if _blend < 1.0:
		_blend = minf(1.0, _blend + dt / (_blend_beats * Clock.beat_len))
		var k := _blend * _blend * (3.0 - 2.0 * _blend)
		pose = _mix(_from, pose, k)
	if live and _chorus_at < _chorus_length:
		pose = _chorus_pose(pose)
	_pose = pose
	_apply(pose)


func _chorus_pose(current: Dictionary) -> Dictionary:
	var t := _chorus_at / _chorus_length
	var expand := 1.0 - pow(1.0 - t, 2.35)
	var focus := _target_for("drummer").lerp(_band_at, lerpf(0.45, 1.0, expand))
	focus.y = lerpf(1.01, 1.16, expand)
	var arc := {
		"target": focus,
		"az": _chorus_side * lerpf(13.0, -16.0, expand),
		"el": lerpf(7.0, 23.0, expand),
		"dist": lerpf(6.0, 10.7, expand),
		"fov": lerpf(39.0, 40.5, expand),
		"roll": _chorus_side * 2.4 * sin(PI * (0.17 + t * 0.79)),
	}
	return _mix(current, arc, 1.0 - smoothstep(0.60, 1.0, t))


func _apply(pose: Dictionary) -> void:
	var pulse := G.beat_pulse
	var handheld_az := 0.35 * sin(_t * 0.37) + 0.18 * sin(_t * 0.91 + 1.3)
	var handheld_el := 0.22 * sin(_t * 0.53 + 0.4) + 0.10 * sin(_t * 1.17)
	az = pose.az + handheld_az
	el = pose.el + handheld_el
	distance = pose.dist * (1.0 - 0.010 * pulse - 0.045 * _kick)
	var fov: float = pose.fov - 1.2 * _kick - 0.4 * pulse
	var a := deg_to_rad(az)
	var e := deg_to_rad(el)
	var target: Vector3 = pose.target
	var offset := Vector3(sin(a) * cos(e), sin(e), cos(a) * cos(e)) * distance
	var shake := G.shake * 0.03
	var jitter := Vector3(sin(_t * 47.0), cos(_t * 41.0), sin(_t * 37.0)) * shake
	camera.fov = fov
	camera.position = target + offset + jitter
	camera.look_at(target, Vector3.UP)
	# 瞄准点往下移，主体就在画面里往上走。
	var lift := 2.0 * distance * tan(deg_to_rad(fov) * 0.5) * lerpf(TITLE_LIFT, LIVE_LIFT, live_amount)
	camera.look_at(target - camera.basis.y * lift, Vector3.UP)
	camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(pose.roll + 0.25 * sin(_t * 0.43)))
