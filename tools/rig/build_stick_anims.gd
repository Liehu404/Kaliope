extends SceneTree
## 生成四位乐手的待机与演奏动画。运行：
##   godot --headless --path . --script res://tools/rig/build_stick_anims.gd
## 动画存进各乐手场景的 Idle 与 Play 两个 AnimationPlayer，时间单位是拍（112 BPM 下 1 拍约 0.536 秒）。
## 待机是 4 拍循环，演奏是一次性的短动作，叠加在待机之上，所以任何时刻触发都不会跳变。
##
## 所有动作遵循三条：先预备再击打，击打后过冲回弹，躯干比肢体晚半拍跟随。

const Kit := preload("res://tools/rig/anim_kit.gd")
const Defs := preload("res://tools/rig/role_defs.gd")
const Spec := preload("res://scripts/rig/rig_spec.gd")

const BEAT := 60.0 / 112.0
const LOOP_BEATS := 8.0


func _initialize() -> void:
	for role in Spec.ROLES:
		var packed: PackedScene = load("res://scenes/band/%s.tscn" % role)
		var scene := packed.instantiate()
		var idle_lib := AnimationLibrary.new()
		var play_lib := AnimationLibrary.new()
		match role:
			"guitar": _guitar(idle_lib, play_lib, false)
			"bass": _guitar(idle_lib, play_lib, true)
			"keys": _keys(idle_lib, play_lib)
			"drummer": _drums(idle_lib, play_lib)
		var idle: AnimationPlayer = scene.get_node("Idle")
		var play: AnimationPlayer = scene.get_node("Play")
		for lib_name in idle.get_animation_library_list():
			idle.remove_animation_library(lib_name)
		for lib_name in play.get_animation_library_list():
			play.remove_animation_library(lib_name)
		idle.add_animation_library("", idle_lib)
		play.add_animation_library("", play_lib)
		idle.root_node = NodePath("../Rig")
		play.root_node = NodePath("../Rig")
		idle.autoplay = "groove"
		_own(scene, scene)
		var out := PackedScene.new()
		out.pack(scene)
		var err := ResourceSaver.save(out, "res://scenes/band/%s.tscn" % role)
		print(role, ": ", idle_lib.get_animation_list(), " + ", play_lib.get_animation_list(), " ", "ok" if err == OK else "error %d" % err)
		scene.free()
	quit()


## 每段演奏动画都带上同一角色用到的全部控制器。没用到的补一条归零的轨，
## 这样动画之间用 play_with_capture 衔接时，上一段留下的偏移会被平滑带回零，不会残留。
func _pad(lib: AnimationLibrary) -> void:
	var union := {}
	for clip_name in lib.get_animation_list():
		var clip := lib.get_animation(clip_name)
		for i in clip.get_track_count():
			union[str(clip.track_get_path(i))] = clip.track_get_type(i)
	for clip_name in lib.get_animation_list():
		var clip := lib.get_animation(clip_name)
		var have := {}
		for i in clip.get_track_count():
			have[str(clip.track_get_path(i))] = true
		for path: String in union:
			if have.has(path):
				continue
			if union[path] == Animation.TYPE_POSITION_3D:
				Kit.pos(clip, path, [[0.0, Vector3.ZERO], [clip.length, Vector3.ZERO]])
			else:
				Kit.rot(clip, path, [[0.0, Vector3.ZERO], [clip.length, Vector3.ZERO]])


func _own(node: Node, owner: Node) -> void:
	for child in node.get_children():
		if child.owner == null:
			child.owner = owner
		_own(child, owner)


func _sec(beats: float) -> float:
	return beats * BEAT


# ---------------------------------------------------------------------------
# 吉他与贝斯
# ---------------------------------------------------------------------------

## 待机：重心在两脚之间画八字，右脚打拍，头点在拍上。
func _guitar(idle_lib: AnimationLibrary, play_lib: AnimationLibrary, bass: bool) -> void:
	var role := "bass" if bass else "guitar"
	var rest: Array = Defs.rest(role)
	var amp := 0.6 if bass else 1.0
	var a := Kit.make(_sec(LOOP_BEATS), true)
	Kit.bake_pos(a, "IdleHips", BEAT, func(b: float) -> Vector3:
		return Vector3(0.022 * amp * Kit.wave(b, 4.0), -0.018 * Kit.dip(b) - 0.010 * amp * Kit.wave(b, 2.0, 1.0), 0.0))
	Kit.bake_rot(a, "IdleHips", BEAT, func(b: float) -> Vector3:
		return Vector3(0.0, 4.0 * amp * Kit.wave(b, 8.0), 3.0 * amp * Kit.wave(b, 4.0)))
	Kit.bake_rot(a, "IdleSpine", BEAT, func(b: float) -> Vector3:
		return Vector3(2.0 * Kit.dip(b + 0.25) + 1.0 * Kit.wave(b, 4.0, 0.6), 3.0 * amp * Kit.wave(b, 8.0, 0.8), -3.5 * amp * Kit.wave(b, 4.0, 0.5)))
	Kit.bake_rot(a, "IdleChest", BEAT, func(b: float) -> Vector3:
		return Vector3(1.2 * Kit.dip(b + 0.3), 2.0 * Kit.wave(b, 8.0, 1.2), -2.0 * Kit.wave(b, 4.0, 0.9)))
	Kit.bake_rot(a, "IdleHead", BEAT, func(b: float) -> Vector3:
		return Vector3(5.0 * Kit.dip(b + 0.15) - 1.5, 6.0 * Kit.wave(b, 8.0, 2.0), 3.0 * Kit.wave(b, 4.0, 1.4)))
	# 拨弦手随拍轻晃，按弦手沿琴颈缓慢滑动。
	Kit.bake_pos(a, "HandR", BEAT, func(b: float) -> Vector3:
		return rest[0] + Vector3(0.0, 0.020 * Kit.wave(b, 1.0, 0.0) * amp, 0.008 * Kit.dip(b)))
	Kit.bake_pos(a, "HandL", BEAT, func(b: float) -> Vector3:
		return rest[1] + Defs.neck_dir(role) * (0.045 * Kit.wave(b, 8.0, 0.4)) + Vector3(0, 0.006 * Kit.wave(b, 2.0), 0))
	# 脚：右脚点地打拍，左脚重心随拍压下。
	Kit.bake_pos(a, "FootR", BEAT, func(b: float) -> Vector3:
		return rest[2] + Vector3(0, 0.05 * pow(maxf(0.0, cos(TAU * (b - 0.12))), 6.0), 0))
	Kit.bake_pos(a, "FootL", BEAT, func(b: float) -> Vector3:
		return rest[3] + Vector3(0.012 * Kit.wave(b, 4.0, 0.5), 0, 0))
	idle_lib.add_animation("groove", a)

	# 弹奏：右手下扫 / 上扫，按弦手换把，躯干与头随击打前倾。
	var down := _strum(rest, true, amp)
	var up := _strum(rest, false, amp)
	play_lib.add_animation("strum_down", down)
	play_lib.add_animation("strum_up", up)
	for lane in 4:
		play_lib.add_animation("note_%d" % lane, _fret_note(rest, role, lane, amp))
	play_lib.add_animation("power", _power_chord(rest, role, amp))


func _strum(rest: Array, down: bool, amp: float) -> Animation:
	var sign := 1.0 if down else -1.0
	var a := Kit.make(0.42)
	var contact := Vector3(0.0, -0.130 * sign, 0.012)
	Kit.pos(a, "HandR/Hit", [
		[0.0, Vector3.ZERO],
		[0.040, Vector3(0.0, 0.080 * sign, 0.020)],      # 预备：向反方向抬
		[0.095, contact],                                # 击弦
		[0.165, Vector3(0.0, -0.040 * sign, 0.005)],     # 过冲后回弹
		[0.42, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [
		[0.0, Vector3.ZERO],
		[0.050, Vector3(-1.5 * sign, 0.0, 1.5)],
		[0.130, Vector3(4.5 * sign * amp, 0.0, -3.0 * amp)],
		[0.42, Vector3.ZERO]])
	Kit.rot(a, "HitChest", [[0.0, Vector3.ZERO], [0.160, Vector3(3.0 * sign, -2.0, 0.0)], [0.42, Vector3.ZERO]])
	Kit.rot(a, "HitHead", [[0.0, Vector3.ZERO], [0.070, Vector3(-2.0, 0.0, 0.0)], [0.200, Vector3(7.0 * amp, 2.0, 0.0)], [0.42, Vector3.ZERO]])
	Kit.pos(a, "HitHips", [[0.0, Vector3.ZERO], [0.120, Vector3(0.0, -0.025, 0.0)], [0.42, Vector3.ZERO]])
	return a


func _fret_note(rest: Array, role: String, lane: int, amp: float) -> Animation:
	var a := Kit.make(0.36)
	var along: Vector3 = Defs.neck_dir(role)
	var shift := (float(lane) - 1.5) * 0.085
	Kit.pos(a, "HandL/Hit", [
		[0.0, Vector3.ZERO],
		[0.060, along * shift + Vector3(0, 0.010, -0.010)],
		[0.130, along * shift],
		[0.36, Vector3.ZERO]])
	Kit.pos(a, "HandR/Hit", [
		[0.0, Vector3.ZERO],
		[0.040, Vector3(0.0, 0.040, 0.015)],
		[0.090, Vector3(0.0, -0.070, 0.010)],
		[0.160, Vector3(0.0, -0.020, 0.0)],
		[0.36, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [[0.0, Vector3.ZERO], [0.100, Vector3(3.0 * amp, 0.0, -2.0)], [0.36, Vector3.ZERO]])
	Kit.rot(a, "HitHead", [[0.0, Vector3.ZERO], [0.130, Vector3(5.0 * amp, 3.0 * (lane - 1.5), 0.0)], [0.36, Vector3.ZERO]])
	return a


func _power_chord(rest: Array, role: String, amp: float) -> Animation:
	var a := Kit.make(0.62)
	Kit.pos(a, "HandR/Hit", [
		[0.0, Vector3.ZERO],
		[0.080, Vector3(0.0, 0.150, 0.030)],
		[0.150, Vector3(0.0, -0.120, 0.020)],
		[0.240, Vector3(0.0, -0.030, 0.0)],
		[0.62, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [[0.0, Vector3.ZERO], [0.090, Vector3(-4.0, 0.0, 4.0)], [0.190, Vector3(8.0 * amp, 0.0, -6.0 * amp)], [0.62, Vector3.ZERO]])
	Kit.rot(a, "HitHead", [[0.0, Vector3.ZERO], [0.090, Vector3(-5.0, 0.0, 0.0)], [0.230, Vector3(12.0 * amp, 0.0, 0.0)], [0.62, Vector3.ZERO]])
	Kit.pos(a, "HitHips", [[0.0, Vector3.ZERO], [0.160, Vector3(0.0, -0.060, 0.0)], [0.62, Vector3.ZERO]])
	Kit.pos(a, "FootR/Hit", [[0.0, Vector3.ZERO], [0.060, Vector3(0.0, 0.060, 0.0)], [0.170, Vector3.ZERO]])
	return a


# ---------------------------------------------------------------------------
# 键盘
# ---------------------------------------------------------------------------

func _keys(idle_lib: AnimationLibrary, play_lib: AnimationLibrary) -> void:
	var rest: Array = Defs.rest("keys")
	var a := Kit.make(_sec(LOOP_BEATS), true)
	Kit.bake_pos(a, "IdleHips", BEAT, func(b: float) -> Vector3:
		return Vector3(0.015 * Kit.wave(b, 4.0), -0.010 * Kit.dip(b), 0.0))
	Kit.bake_rot(a, "IdleSpine", BEAT, func(b: float) -> Vector3:
		return Vector3(2.5 * Kit.dip(b + 0.2) + 3.0, 2.0 * Kit.wave(b, 8.0), -4.0 * Kit.wave(b, 4.0, 0.4)))
	Kit.bake_rot(a, "IdleChest", BEAT, func(b: float) -> Vector3:
		return Vector3(1.5 * Kit.dip(b + 0.3), 3.0 * Kit.wave(b, 8.0, 1.0), -2.5 * Kit.wave(b, 4.0, 0.8)))
	Kit.bake_rot(a, "IdleHead", BEAT, func(b: float) -> Vector3:
		return Vector3(5.0 * Kit.dip(b + 0.1) + 4.0, 8.0 * Kit.wave(b, 8.0, 1.6), 4.0 * Kit.wave(b, 4.0, 1.2)))
	# 双手在键盘上方各自轻微起伏，左右错开半拍。
	Kit.bake_pos(a, "HandR", BEAT, func(b: float) -> Vector3:
		return rest[0] + Vector3(0.050 * Kit.wave(b, 8.0, 0.0), 0.012 * Kit.wave(b, 1.0, 0.5), 0.0))
	Kit.bake_pos(a, "HandL", BEAT, func(b: float) -> Vector3:
		return rest[1] + Vector3(-0.050 * Kit.wave(b, 8.0, 1.5), 0.012 * Kit.wave(b, 1.0, 1.5), 0.0))
	Kit.bake_pos(a, "FootR", BEAT, func(b: float) -> Vector3:
		return rest[2] + Vector3(0, 0.040 * pow(maxf(0.0, cos(TAU * (b - 0.06))), 6.0), 0))
	Kit.bake_pos(a, "FootL", BEAT, func(b: float) -> Vector3:
		return rest[3] + Vector3(0, 0.020 * pow(maxf(0.0, cos(TAU * (b - 0.56))), 6.0), 0))
	idle_lib.add_animation("groove", a)

	for lane in 4:
		play_lib.add_animation("note_%d" % lane, _key_note(lane))
	play_lib.add_animation("chord", _key_chord())
	play_lib.add_animation("run", _key_run())


## 单音：一只手按下，另一只手轻轻跟随。lane 0..3 对应键盘上从低到高的四个位置。
func _key_note(lane: int) -> Animation:
	var a := Kit.make(0.34)
	var x := 0.30 - lane * 0.20
	var left_hand := lane < 2
	var main := "HandL/Hit" if left_hand else "HandR/Hit"
	var other := "HandR/Hit" if left_hand else "HandL/Hit"
	var rest_x: float = (Defs.rest("keys")[1] if left_hand else Defs.rest("keys")[0]).x
	var travel := x - rest_x
	Kit.pos(a, main, [
		[0.0, Vector3.ZERO],
		[0.050, Vector3(travel * 0.8, 0.045, 0.0)],
		[0.100, Vector3(travel, -0.040, 0.0)],
		[0.170, Vector3(travel, -0.022, 0.0)],
		[0.34, Vector3.ZERO]])
	Kit.pos(a, other, [[0.0, Vector3.ZERO], [0.110, Vector3(0.0, 0.020, 0.0)], [0.34, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [[0.0, Vector3.ZERO], [0.100, Vector3(2.0, 3.0 * (1.0 if left_hand else -1.0), 0.0)], [0.34, Vector3.ZERO]])
	Kit.rot(a, "HitHead", [[0.0, Vector3.ZERO], [0.130, Vector3(4.0, 0.0, 0.0)], [0.34, Vector3.ZERO]])
	return a


func _key_chord() -> Animation:
	var a := Kit.make(0.50)
	for path in ["HandR/Hit", "HandL/Hit"]:
		Kit.pos(a, path, [
			[0.0, Vector3.ZERO],
			[0.050, Vector3(0.0, 0.085, 0.0)],
			[0.100, Vector3(0.0, -0.045, 0.0)],
			[0.180, Vector3(0.0, -0.025, 0.0)],
			[0.50, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [[0.0, Vector3.ZERO], [0.060, Vector3(-3.0, 0.0, 0.0)], [0.140, Vector3(6.0, 0.0, 0.0)], [0.50, Vector3.ZERO]])
	Kit.rot(a, "HitHead", [[0.0, Vector3.ZERO], [0.070, Vector3(-4.0, 0.0, 0.0)], [0.170, Vector3(9.0, 0.0, 0.0)], [0.50, Vector3.ZERO]])
	Kit.pos(a, "HitHips", [[0.0, Vector3.ZERO], [0.120, Vector3(0.0, -0.030, 0.0)], [0.50, Vector3.ZERO]])
	return a


## 琶音：右手从低到高扫过键盘。
func _key_run() -> Animation:
	var a := Kit.make(0.62)
	var keys := [[0.0, Vector3.ZERO]]
	for i in 6:
		var t := 0.040 + i * 0.062
		keys.append([t, Vector3(0.25 - i * 0.11, 0.050, 0.0)])
		keys.append([t + 0.030, Vector3(0.25 - i * 0.11, -0.035, 0.0)])
	keys.append([0.62, Vector3.ZERO])
	Kit.pos(a, "HandR/Hit", keys)
	Kit.pos(a, "HandL/Hit", [[0.0, Vector3.ZERO], [0.200, Vector3(0.0, 0.025, 0.0)], [0.62, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [[0.0, Vector3.ZERO], [0.400, Vector3(2.0, -6.0, 0.0)], [0.62, Vector3.ZERO]])
	Kit.rot(a, "HitHead", [[0.0, Vector3.ZERO], [0.400, Vector3(3.0, -10.0, 0.0)], [0.62, Vector3.ZERO]])
	return a


# ---------------------------------------------------------------------------
# 鼓
# ---------------------------------------------------------------------------

func _drums(idle_lib: AnimationLibrary, play_lib: AnimationLibrary) -> void:
	var rest: Array = Defs.rest("drummer")
	var a := Kit.make(_sec(LOOP_BEATS), true)
	# 待机：躯干随拍点头，双手在鼓面上方交替轻点（只是空敲，不触鼓面），右脚踩底鼓。
	Kit.bake_pos(a, "IdleHips", BEAT, func(b: float) -> Vector3:
		return Vector3(0.010 * Kit.wave(b, 4.0), -0.014 * Kit.dip(b), 0.0))
	Kit.bake_rot(a, "IdleSpine", BEAT, func(b: float) -> Vector3:
		return Vector3(4.0 * Kit.dip(b + 0.15) + 3.0, 3.0 * Kit.wave(b, 4.0, 0.3), -2.0 * Kit.wave(b, 2.0)))
	Kit.bake_rot(a, "IdleChest", BEAT, func(b: float) -> Vector3:
		return Vector3(2.0 * Kit.dip(b + 0.25), 4.0 * Kit.wave(b, 2.0, 1.0), 0.0))
	Kit.bake_rot(a, "IdleHead", BEAT, func(b: float) -> Vector3:
		return Vector3(6.0 * Kit.dip(b + 0.1), 5.0 * Kit.wave(b, 4.0, 1.5), 3.0 * Kit.wave(b, 2.0, 0.5)))
	Kit.bake_pos(a, "HandR", BEAT, func(b: float) -> Vector3:
		var tap := 0.030 * pow(maxf(0.0, cos(TAU * (b - 0.50))), 8.0)
		return rest[0] + Vector3(0.020 * Kit.wave(b, 2.0), -tap, 0.0))
	Kit.bake_pos(a, "HandL", BEAT, func(b: float) -> Vector3:
		var tap := 0.030 * pow(maxf(0.0, cos(TAU * (b - 0.0))), 8.0)
		return rest[1] + Vector3(-0.020 * Kit.wave(b, 2.0, 1.0), -tap, 0.0))
	Kit.bake_pos(a, "FootR", BEAT, func(b: float) -> Vector3:
		return rest[2] + Vector3(0, -0.020 * pow(maxf(0.0, cos(TAU * b)), 10.0) + 0.012 * Kit.dip(b + 0.5), 0.0))
	Kit.bake_pos(a, "FootL", BEAT, func(b: float) -> Vector3:
		return rest[3] + Vector3(0, 0.025 * pow(maxf(0.0, cos(TAU * (b - 0.5))), 10.0), 0.0))
	idle_lib.add_animation("groove", a)

	# 打击动作的接触点：手腕的目标 = 鼓面上方 STICK_STANDOFF 处，减去待机时手的静止位置。
	var plans := {
		"snare": ["HandL", "snare"], "tom1": ["HandR", "tom1"], "tom2": ["HandL", "tom2"],
		"floor": ["HandR", "floor"], "hat": ["HandL", "hat"], "crash": ["HandR", "crash"],
	}
	for key: String in plans:
		play_lib.add_animation(key, _drum_hit(rest, plans[key][0], plans[key][1]))
	play_lib.add_animation("kick", _kick())


func _drum_hit(rest: Array, hand: String, pad: String) -> Animation:
	var a := Kit.make(0.40)
	var idx := 0 if hand == "HandR" else 1
	var from: Vector3 = rest[idx]
	var contact: Vector3 = Defs.pad_top(pad) - from
	var side := 1.0 if hand == "HandL" else -1.0
	var lifted := contact + Vector3(0.0, 0.14, 0.02)
	if pad == "crash":
		lifted = contact + Vector3(0.05, 0.12, 0.0)
	var path := hand + "/Hit"
	Kit.pos(a, path, [
		[0.0, Vector3.ZERO],
		[0.050, lifted],                                       # 举到鼓面上方，同时手向目标移动
		[0.095, contact],                                      # 击打，槌尖触面
		[0.140, contact + Vector3(0.0, 0.075, 0.0)],           # 弹起
		[0.40, Vector3.ZERO]])
	var other := "HandL/Hit" if hand == "HandR" else "HandR/Hit"
	Kit.pos(a, other, [[0.0, Vector3.ZERO], [0.100, Vector3(0.0, 0.030, 0.0)], [0.40, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [[0.0, Vector3.ZERO], [0.060, Vector3(-2.0, -5.0 * side, 0.0)], [0.130, Vector3(5.0, 4.0 * side, 0.0)], [0.40, Vector3.ZERO]])
	Kit.rot(a, "HitHead", [[0.0, Vector3.ZERO], [0.130, Vector3(5.0, 3.0 * side, 0.0)], [0.40, Vector3.ZERO]])
	Kit.pos(a, "HitHips", [[0.0, Vector3.ZERO], [0.100, Vector3(0.0, -0.012, 0.0)], [0.40, Vector3.ZERO]])
	return a


func _kick() -> Animation:
	var a := Kit.make(0.30)
	Kit.pos(a, "FootR/Hit", [[0.0, Vector3.ZERO], [0.045, Vector3(0.0, 0.050, -0.020)], [0.095, Vector3(0.0, -0.030, 0.050)], [0.160, Vector3(0.0, 0.015, 0.0)], [0.30, Vector3.ZERO]])
	Kit.rot(a, "HitSpine", [[0.0, Vector3.ZERO], [0.100, Vector3(3.0, 0.0, 0.0)], [0.30, Vector3.ZERO]])
	Kit.pos(a, "HitHips", [[0.0, Vector3.ZERO], [0.100, Vector3(0.0, -0.022, 0.0)], [0.30, Vector3.ZERO]])
	return a
