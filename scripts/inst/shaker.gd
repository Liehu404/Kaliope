class_name Shaker
extends Inst
## 沙锤（9.6）。摇握把。摇的频率吸附到 1/8 网格，能量映射到音量。
## 鼠标版：在面板里来回晃光标（水平速度的反转次数）。目标是长条加抖动符号，条的长度是需要摇多久。
## 弱惩罚：摇动节奏越不规则，出声间隔的随机抖动越大，听起来“散了”。

var energy := 0.0
var _last_sign := 0
var _flips: Array[float] = []
var _grid_next := 0.0
var _cur: Target = null
var _pair: Array[MeshInstance3D] = []
var _spark_t := 0.0
var _bot_t := 0.0
var _irregular := 0.0


func build() -> void:
	var mat := Mat.toon(color, -1, 3.0, true)
	for s in [-1.0, 1.0]:
		var n := Node3D.new()
		n.position = Vector3(s * 0.72, -0.2, 0)
		add_child(n)
		var body := Mat.mesh(n, Geo.prism(24, 0.4, 0.5), mat)
		var neck := Mat.mesh(n, Geo.slab(0.16, 0.9, 0.2, 0.0), mat, Vector3(0, -0.7, 0))
		Mat.mesh(n, Geo.ring(0.3, 0.26), Mat.flat(Color.WHITE), Vector3(0, 0, 0.3))
		_pair.append(body)


func target_spec(ev: Dictionary) -> Dictionary:
	var d := float(ev.get("len", 2)) * Clock.beat_len
	return {"kind": "long", "pos": Vector2(-0.9, 1.5), "radius": 0.2, "length": 1.8, "dur": d, "dir": 1.0, "data": {"dur": d}}


func step(now: float, dt: float) -> void:
	if player.kind == "bot":
		_bot_t += dt
		var x := sin(_bot_t * 17.0) * 0.8 * (1.0 if _want_shake(now) else 0.0)
		player.move_to(panel.global_position + Vector3(x * panel.s, -0.2 * panel.s, 0), dt)
	hand = panel.local_of(player.pos)
	var vx := player.vel.x if player.active else 0.0
	var s := 0
	if absf(vx) > 1.2:
		s = 1 if vx > 0.0 else -1
	if s != 0 and _last_sign != 0 and s != _last_sign:
		_flips.append(now)
		_on_flip(now)
	if s != 0:
		_last_sign = s
	_flips = _flips.filter(func(t: float) -> bool: return now - t < 0.6)
	var rate := _flips.size() / 0.6
	energy = lerpf(energy, clampf(rate / 8.0, 0.0, 1.0), 1.0 - exp(-dt * 10.0))
	if _flips.size() >= 3:
		var gaps: Array[float] = []
		for i in range(1, _flips.size()):
			gaps.append(_flips[i] - _flips[i - 1])
		var mean := 0.0
		for g in gaps:
			mean += g
		mean /= gaps.size()
		var varr := 0.0
		for g in gaps:
			varr += absf(g - mean)
		_irregular = clampf(varr / gaps.size() / maxf(mean, 0.05), 0.0, 1.0)
	else:
		_irregular = lerpf(_irregular, 0.0, dt)
	for i in _pair.size():
		_pair[i].get_parent().rotation.z = sin(Clock.t * 36.0 + i) * energy * 0.35
		_pair[i].get_parent().scale = Vector3.ONE * (1.0 + G.beat_pulse * 0.04 + energy * 0.06)
	_cur = null
	for t in targets:
		if t.state == "holding":
			_cur = t
	if _cur != null and now > _cur.t_hit + _cur.dur:
		_cur.finish()
	elif _cur == null:
		var t := nearest(now)
		if t != null and energy > 0.35 and absf(now - t.t_hit) < 0.3:
			resolve(t, now, energy, "")


func _want_shake(now: float) -> bool:
	for t in targets:
		if t.state == "holding" or (t.state == "wait" and now >= t.t_hit - 0.25):
			return true
	return false


func _on_flip(now: float) -> void:
	# 吸附到 1/8 网格：只允许早了延后，晚了立刻响
	var grid := Clock.beat_len * 0.5
	var b := now / grid
	var snapped := ceilf(b - 0.18) * grid
	var jitter := randfn(0.0, _irregular * 0.045)
	var at := maxf(now, snapped + jitter)
	var vol: float = (0.25 + 0.55 * energy) * float(game.slot_mix(slot, player))
	Sfx.play_at(at, "shaker", Sfx.lin(vol), 0.0, game.bus_for(player, "Inst"))
	Fx.burst(global_position + Vector3(hand.x, hand.y, 0.3) * panel.s, color.lerp(Color.WHITE, 0.4), 3, 2.2, 0.07, 0.35)
	game.cursor_hit(player, 0.3)
