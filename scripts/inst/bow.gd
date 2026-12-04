class_name Bow
extends Inst
## 弓弦（9.4）。弓手水平来回拉，弓速 = 音量，换向 = 换弓；音高手的高度量化到 8 级音阶梯。
## 默认右手是弓、左手选音。鼠标版：鼠标水平移动是弓，按住左键时才出声；音高用滚轮或 W/S 选级，
## 单握把降级（9.4）：音高由谱面指定，音阶梯只显示当前音，玩家只管拉弓。
## 目标是长条，条上光点匀速走完，玩家在这段时间里保持拉弓，弓速不低于阈值。

const HALF := 1.15
const N := 8
const STEP := 0.26
const Y0 := -1.55
const MIN_SPEED := 0.5

var level := 3                      # 音阶梯选中级（0..7）
var tremor := 0.0
var bow_x := 0.0
var _vx := 0.0
var _dir := 0
var _loop_key := ""
var _string_mat: StandardMaterial3D
var _string: MeshInstance3D
var _bow: Node3D
var _rungs: Array[MeshInstance3D] = []
var _rung_mats: Array[StandardMaterial3D] = []
var _note := 0
var _cur: Target = null
var _bot_phase := 0.0
var _prev_x := 0.0
var _stroke_flash := 0.0


func build() -> void:
	_loop_key = "bow%d" % player.id
	_string_mat = Mat.flat(Color.WHITE)
	_string = Mat.mesh(self, Geo.box(HALF * 2.0, 0.05, 0.06), _string_mat, Vector3(-0.35, 0.1, 0))
	_bow = Node3D.new()
	_bow.position = Vector3(0, 0.1, 0.1)
	add_child(_bow)
	Mat.mesh(_bow, Geo.box(0.12, 1.6, 0.14), Mat.toon(color, -1, 3.0))
	Mat.mesh(_bow, Geo.ring(0.12, 0.08), Mat.flat(Color.WHITE), Vector3(0, 0.8, 0.08))
	for i in N:
		var m := Mat.flat(Color.WHITE)
		_rung_mats.append(m)
		_rungs.append(Mat.mesh(self, Geo.box(0.5, 0.07, 0.07), m, Vector3(1.28, Y0 + i * STEP + 0.25, 0)))
	Mat.mesh(self, Geo.box(0.07, N * STEP, 0.07), Mat.flat(Color(1, 1, 1, 0.5)), Vector3(1.28 - 0.3, Y0 + (N - 1) * STEP * 0.5 + 0.25, 0))


func on_retire() -> void:
	Sfx.stop_loop(_loop_key, 0.1)


func target_spec(ev: Dictionary) -> Dictionary:
	var dur_s := float(ev.get("dur", 2.0)) * Clock.beat_len
	var len := 2.0
	return {"kind": "long", "pos": Vector2(-1.15, -1.15), "radius": 0.2, "length": len, "dur": dur_s, "dir": 1.0,
			"data": {"idx": int(ev.get("idx", 0)), "dur": dur_s}}


func on_trig(down: bool) -> void:
	if down:
		_bow_start()


func _bow_active() -> bool:
	return (player.trig or player.kind == "bot") and player.active


func _bow_start() -> void:
	pass


func step(now: float, dt: float) -> void:
	if player.kind == "bot":
		_bot_drive(now, dt)
	hand = panel.local_of(player.pos)
	var x := clampf(hand.x, -HALF, HALF)
	_vx = (x - _prev_x) / maxf(dt, 0.0001)
	_prev_x = x
	bow_x = x
	var sp := absf(_vx)
	# 目标：长条期间保持拉弓
	_cur = null
	for t in targets:
		if t.state == "holding" or (t.state == "wait" and now >= t.t_hit - 0.3 and now <= t.t_hit + t.dur):
			_cur = t
			break
	var tgt_idx := level
	if _cur != null:
		tgt_idx = int(_cur.data["idx"])
	if int(info.get("hands", 1)) < 2 or true:
		# 单握把：音高由谱面指定；有目标时锁到目标音级
		if _cur != null:
			level = tgt_idx
	var playing := _bow_active() and sp > MIN_SPEED * 0.5
	var bar := maxi(Clock.bar, 1)
	_note = Notes.ladder_note(bar, level, "bow")
	if playing:
		var vol := clampf(sp / 3.0, 0.0, 1.0)
		var jerk := absf(sp - absf(_vx))
		tremor = lerpf(tremor, clampf(tremor * 0.9 + absf(_vx - _prev_dir_v()) * 0.02, 0.0, 1.0), 0.2)
		if _dir != 0 and signf(_vx) != float(_dir) and sp > 0.4:
			_change_bow(now)
		_dir = 1 if _vx > 0.0 else -1
		_ensure_loop()
		Sfx.set_loop(_loop_key, Sfx.lin(vol * 0.5 * game.slot_mix(slot, player)), 0.0)
		if _cur != null:
			if _cur.state == "wait" and sp > MIN_SPEED:
				var res := resolve(_cur, now, vol, "", 0.0, 0.0)
				if res["tier"] != "miss":
					Sfx.set_loop(_loop_key, Sfx.lin(vol * 0.5 * game.slot_mix(slot, player)), float(res["cents"]))
					_cur.hold_ok = 0.0
			elif _cur.state == "holding":
				_cur.hold_ok += dt
	else:
		Sfx.set_loop(_loop_key, -80.0)
		_dir = 0
		tremor = maxf(0.0, tremor - dt)
	if _cur != null and _cur.state == "holding" and now > _cur.t_hit + _cur.dur:
		_cur.finish()
	_visual(dt, sp)


var _pv := 0.0
func _prev_dir_v() -> float:
	var r := _pv
	_pv = _vx
	return r


func _ensure_loop() -> void:
	var name := "bow_%d" % _note
	if _loop_name != name:
		_loop_name = name
		Sfx.start_loop(_loop_key, name, -80.0, game.bus_for(player, "Inst"))


var _loop_name := ""


func _change_bow(now: float) -> void:
	_stroke_flash = 1.0
	Fx.burst(global_position + Vector3(bow_x, 0.1, 0.3) * panel.s, color, 3, 1.6, 0.08, 0.3)


func _visual(dt: float, sp: float) -> void:
	_bow.position.x = bow_x
	_bow.rotation.z = clampf(_vx * -0.04, -0.2, 0.2)
	_stroke_flash = maxf(0.0, _stroke_flash - dt * 5.0)
	var shake := tremor * 0.05 + sp * 0.004
	_string.position.y = 0.1 + sin(Clock.t * 80.0) * shake
	var c := color.lerp(Color.WHITE, 0.4 + _stroke_flash * 0.5)
	_string_mat.albedo_color = Color(c.r, c.g, c.b, 1.0) * (1.0 + clampf(sp * 0.2, 0.0, 1.0))
	_string_mat.albedo_color.a = 1.0
	for i in N:
		var is_cur := i == level
		var is_tgt := _cur != null and int(_cur.data["idx"]) == i
		var chord := i == 0 or i == 2 or i == 4 or i == 7
		var cc := color if (is_cur or is_tgt) else Color.WHITE
		_rung_mats[i].albedo_color = Color(cc.r, cc.g, cc.b, 1.0) * (1.6 if (is_cur or is_tgt) else (0.8 if chord else 0.45))
		_rung_mats[i].albedo_color.a = 1.0
		_rungs[i].scale.x = 1.35 if is_tgt else (1.15 if is_cur else 1.0)


## 鼠标版：滚轮 / W S 选音级（双握把时是第二只手的高度）
func nudge(d: int) -> void:
	level = clampi(level + d, 0, N - 1)


func _bot_drive(now: float, dt: float) -> void:
	_bot_phase += dt
	var want := 0.0
	for t in targets:
		if t.state == "wait" and now >= t.t_hit - 0.4 or t.state == "holding":
			want = 1.0
			break
	if want > 0.0:
		var x := sin(_bot_phase * 2.6) * HALF * 0.9
		player.move_to(panel.global_position + Vector3(x * panel.s, 0.1 * panel.s, 0), dt)
		player.trig = true
	else:
		player.trig = false
		player.move_to(panel.global_position + Vector3(0, 0.1, 0), dt)
