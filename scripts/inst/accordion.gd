class_name Accordion
extends Inst
## 手风琴（9.3）。风箱长度由握把离身体中心的距离决定（单握把版：距离×2÷臂展）。
## 间距变化速度 = 气流 = 音量；拉到头转向的瞬间出一个重音。目标：风箱开端或合端的双箭头球，环合拢时在那一端换向。
## 和弦跟着歌走；谱面里的 chord 事件是和弦圆点上的圆球，环合拢时按握把按钮。

const HALF := 1.3
const N_FOLD := 9

var length := 0.0                  # 0..1
var flow := 0.0
var folds: Array[MeshInstance3D] = []
var fold_mat: ShaderMaterial
var dots: Array[MeshInstance3D] = []
var dot_mats: Array[StandardMaterial3D] = []
var chord := ""
var leak := 0.0
var _prev_len := 0.0
var _dir := 0
var _ext := 0.0                    # 当前这一程的极值
var _loop: AudioStreamPlayer
var _shake := 0.0
var _bot_goal := 0.0
var _bot_next := 0.0
var _ends: Node3D


func build() -> void:
	fold_mat = Mat.toon(color, -1, 2.5)
	for i in N_FOLD:
		var f := Mat.mesh(self, Geo.box(0.16, 1.2, 0.5), fold_mat, Vector3(0, -0.1, 0))
		folds.append(f)
	_ends = Node3D.new()
	add_child(_ends)
	for s in [-1.0, 1.0]:
		var box := Mat.mesh(_ends, Geo.box(0.34, 1.5, 0.6), Mat.toon(Color.WHITE, -1, 3.0), Vector3(s * 0.2, -0.1, 0))
		box.set_meta("s", s)
	for i in 3:
		var m := Mat.flat(Color.WHITE)
		dot_mats.append(m)
		dots.append(Mat.mesh(self, Geo.disc(0.17, 0.08), m, Vector3(-0.6 + i * 0.6, -1.35, 0.1)))
	_set_chord(Clock.chord_at(maxi(Clock.bar, 1)))


func on_retire() -> void:
	Sfx.stop_loop("acc%d" % player.id, 0.1)


func _set_chord(c: String) -> void:
	if c == chord:
		return
	chord = c
	_loop = Sfx.start_loop("acc%d" % player.id, "acc_" + c, -80.0, game.bus_for(player, "Inst"))


func target_spec(ev: Dictionary) -> Dictionary:
	if ev["type"] == "chord":
		return {"kind": "ball", "pos": Vector2(-0.6 + 0.6 * float(posmod(int(ev["beat"] / 8.0), 3)), -1.35), "radius": 0.2, "data": {"btn": true}}
	var open: bool = ev.get("end", "open") == "open"
	var px := HALF * (1.0 if open else 0.0) * (1.0 if hand.x >= 0.0 else -1.0)
	return {"kind": "dbl", "pos": Vector2(px if open else 0.0, 0.0), "radius": 0.3, "data": {"open": open}}


func on_swing(_p: float) -> void:
	pass


func step(now: float, dt: float) -> void:
	hand = panel.local_of(player.pos)
	if player.kind == "bot":
		_bot_drive(now, dt)
		hand = panel.local_of(player.pos)
	var want := clampf(absf(hand.x) / HALF, 0.0, 1.0) if player.active else length
	length = lerpf(length, want, 1.0 - exp(-dt * 24.0))
	var v := (length - _prev_len) / maxf(dt, 0.0001)
	flow = lerpf(flow, absf(v), 1.0 - exp(-dt * 14.0))
	var d := 0
	if absf(v) > 0.35:
		d = 1 if v > 0.0 else -1
	if d != 0:
		if _dir != 0 and d != _dir:
			_turn(_dir, now)
			_ext = length
		_dir = d
	_prev_len = length
	_set_chord(Clock.chord_at(maxi(Clock.bar, 1)))
	leak = maxf(0.0, leak - dt * 0.5)
	var vol := clampf(flow, 0.0, 1.0)
	var wob := 1.0 - leak * 0.5 * (0.5 + 0.5 * sin(Clock.t * 31.0))
	Sfx.set_loop("acc%d" % player.id, Sfx.lin(vol * 0.55 * wob * game.slot_mix(slot, player)) if vol > 0.03 else -80.0)
	_layout(dt)
	var cur_chord_idx := ["Am", "F", "C", "G", "Dm"].find(chord)
	for i in 3:
		var on := i == posmod(cur_chord_idx, 3)
		dot_mats[i].albedo_color = Color(color.r, color.g, color.b, 1.0).lerp(Color.WHITE, 0.7 if on else 0.0) * (1.4 if on else 0.55)
		dot_mats[i].albedo_color.a = 1.0
		dots[i].scale = Vector3.ONE * (1.25 if on else 0.9)
	if player.btn:
		pass


func _layout(_dt: float) -> void:
	var side := 1.0 if hand.x >= 0.0 else -1.0
	var end_x := lerpf(0.3, HALF, length)
	_ends.get_child(0).position.x = -0.0 - 0.2
	_ends.get_child(1).position.x = side * end_x
	_ends.get_child(0).position.x = 0.0
	var span := absf(end_x)
	for i in N_FOLD:
		var k := (i + 0.5) / N_FOLD
		var f := folds[i]
		f.position.x = side * span * k
		f.scale = Vector3(1.0, 0.82 + 0.18 * sin(i * PI) + 0.2 * length - flow * 0.02 * sin(Clock.t * 60.0 + i) * (1.0 + leak * 3.0), 1.0)
		f.rotation.z = (-1.0 if i % 2 == 0 else 1.0) * 0.12 * (1.0 - length * 0.5) * (1.0 + flow * 0.4)


## 换向：拉到头转为合拢，或相反。极值接近一端时才算有效的重音。
func _turn(old_dir: int, now: float) -> void:
	var at_open := old_dir > 0
	var depth := length if at_open else 1.0 - length
	var t := nearest(now, func(tg: Target) -> bool: return tg.data.has("open") and bool(tg.data["open"]) == at_open)
	if t != null and depth > 0.55:
		var res := resolve(t, now, 0.8, "acc_" + chord)
		if res["tier"] != "miss" and res["tier"] != "perfect" and res["tier"] != "normal":
			leak = 1.0
	elif depth > 0.5 and flow > 0.3:
		Sfx.play("swell", Sfx.lin(0.25 * game.slot_mix(slot, player)), 0.0, game.bus_for(player, "Inst"))
	Fx.burst(global_position + Vector3(hand.x, 0, 0.3), color, 4, 2.0, 0.1, 0.35)


## 和弦按钮：右键、Shift
func on_btn(down: bool) -> void:
	if not down or retired:
		return
	var t := nearest(now_t(), func(tg: Target) -> bool: return tg.data.has("btn"))
	if t != null:
		resolve(t, now_t(), 0.8, "bell_%d" % int(Clock.ladder(chord)[4] + 12 + 12))


func _bot_drive(now: float, dt: float) -> void:
	# 机器人的风箱：按谱面里最近一个换向目标的节奏来回拉
	if now >= _bot_next:
		var tgt: Target = null
		for t in targets:
			if t.state == "wait" and t.data.has("open"):
				tgt = t
				break
		if tgt != null:
			_bot_goal = HALF * 0.95 if tgt.data["open"] else 0.05
		else:
			_bot_goal = HALF * 0.95 if _bot_goal < HALF * 0.5 else 0.05
		_bot_next = now + 0.9
	var x := lerpf(absf(hand.x), _bot_goal, 1.0 - exp(-dt * 5.0))
	player.move_to(panel.global_position + Vector3(x * panel.s, 0, 0), dt)
	if randf() < 0.05 and player.kind == "bot":
		pass
