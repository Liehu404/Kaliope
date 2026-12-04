class_name Wind
extends Inst
## 吹奏（9.5）。握把举到嘴边（光标进入嘴高圈）并按住扳机出声，倾斜手腕改音高，松开断音。
## 鼠标版：光标移进面板上沿的发光圈，按住左键吹，滚轮 / W S 改音级（代替手腕倾斜）。
## 起音偏差体现为音头偏移，气声噪声增加（Judge 的偏差同样决定音分）。

const MOUTH := Vector2(0, 1.35)
const MOUTH_R := 0.5
const LEVELS := 5

var level := 2
var blowing := false
var _loop_key := ""
var _loop_name := ""
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _dots: Array[MeshInstance3D] = []
var _dot_mats: Array[StandardMaterial3D] = []
var _cur: Target = null
var _breath := 0.0
var _bot_blow := false


func build() -> void:
	_loop_key = "wind%d" % player.id
	_ring_mat = Mat.flat(Color.WHITE)
	_ring = Mat.mesh(self, Geo.ring(MOUTH_R, MOUTH_R - 0.07), _ring_mat, Vector3(MOUTH.x, MOUTH.y, 0))
	Mat.mesh(self, Geo.disc(0.26, 0.08), Mat.toon(color, -1, 2.5, true), Vector3(MOUTH.x, MOUTH.y, -0.05))
	Mat.mesh(self, Geo.slab(0.5, 2.0, 0.2, 0.0), Mat.toon(color, -1, 3.0), Vector3(0, -0.25, -0.05)).rotation.z = 0.0
	for i in LEVELS:
		var m := Mat.flat(Color.WHITE)
		_dot_mats.append(m)
		_dots.append(Mat.mesh(self, Geo.disc(0.12, 0.06), m, Vector3(1.05, -0.9 + i * 0.5, 0.05)))


func on_retire() -> void:
	Sfx.stop_loop(_loop_key, 0.1)


func target_spec(ev: Dictionary) -> Dictionary:
	var lv := clampi(int(ev.get("level", 2)), 0, LEVELS - 1)
	return {"kind": "long", "pos": Vector2(1.05, -0.9 + lv * 0.5), "radius": 0.2, "length": 0.0, "dur": float(ev.get("dur", 2.0)) * Clock.beat_len,
			"dir": 0.0, "data": {"level": lv, "dur": float(ev.get("dur", 2.0)) * Clock.beat_len}}


func in_mouth() -> bool:
	return player.active and hand.distance_to(MOUTH) <= MOUTH_R


func on_trig(down: bool) -> void:
	if down and in_mouth():
		_start_blow(now_t())
	elif not down:
		_stop_blow()


func _start_blow(now: float) -> void:
	blowing = true
	var bar := maxi(Clock.bar, 1)
	var note := Notes.ladder_note(bar, level + 1, "wind")
	var t := nearest(now, func(tg: Target) -> bool: return int(tg.data.get("level", -1)) == level)
	var cents := 0.0
	var vol := 0.6
	if t != null:
		note = int(t.ev["note"])
		var res := resolve(t, now, 0.7, "", 0.0, 0.0)
		cents = float(res["cents"])
		_breath = 0.0 if res["tier"] in ["perfect", "normal"] else 1.0
		_cur = t
		vol = float(res["vol"])
	_loop_name = "wind_%d" % note
	var at := maxf(now, t.t_hit) if t != null and now < t.t_hit else now
	var p := Sfx.start_loop(_loop_key, _loop_name, Sfx.lin(0.5 * vol * game.slot_mix(slot, player)), game.bus_for(player, "Inst"))
	if p != null:
		p.pitch_scale = pow(2.0, cents / 1200.0)
		if at > now:
			p.volume_db = -80.0
			get_tree().create_timer(at - now).timeout.connect(func():
				if is_instance_valid(p) and blowing:
					p.volume_db = Sfx.lin(0.5 * vol * game.slot_mix(slot, player)))


func _stop_blow() -> void:
	blowing = false
	Sfx.stop_loop(_loop_key, 0.12)
	if _cur != null and is_instance_valid(_cur):
		_cur.finish()
	_cur = null


func nudge(d: int) -> void:
	level = clampi(level + d, 0, LEVELS - 1)


func step(now: float, dt: float) -> void:
	if player.kind == "bot":
		_bot_drive(now, dt)
	hand = panel.local_of(player.pos)
	if blowing and (not player.trig or not in_mouth()):
		_stop_blow()
	if blowing and _cur != null and is_instance_valid(_cur) and now > _cur.t_hit + _cur.dur + 0.05:
		_cur.finish()
		_cur = null
	var hover := in_mouth()
	var c := color.lerp(Color.WHITE, 0.8 if blowing else (0.45 if hover else 0.15))
	_ring_mat.albedo_color = Color(c.r, c.g, c.b, 1.0) * (1.8 if blowing else (1.2 if hover else 0.8))
	_ring_mat.albedo_color.a = 1.0
	_ring.scale = Vector3.ONE * (1.0 + (0.08 * sin(Clock.t * 14.0) if blowing else 0.0) + G.beat_pulse * 0.03)
	_breath = maxf(0.0, _breath - dt * 0.3)
	for i in LEVELS:
		var sel := i == level
		var tg := false
		for t in targets:
			if int(t.data.get("level", -1)) == i and t.state != "miss":
				tg = true
		var cc := color if (sel or tg) else Color.WHITE
		_dot_mats[i].albedo_color = Color(cc.r, cc.g, cc.b, 1.0) * (1.8 if sel else (1.1 if tg else 0.45))
		_dot_mats[i].albedo_color.a = 1.0
		_dots[i].scale = Vector3.ONE * (1.35 if sel else 1.0)
	if blowing and Engine.get_frames_drawn() % 3 == 0:
		Fx.burst(global_position + Vector3(MOUTH.x, MOUTH.y, 0.3) * panel.s, color, 1, 1.6, 0.07, 0.4)


func _bot_drive(now: float, dt: float) -> void:
	var want: Target = null
	for t in targets:
		if (t.state == "wait" and now >= t.t_hit - 0.3) or t.state == "holding":
			want = t
			break
	var mouth_w := panel.global_position + Vector3(MOUTH.x, MOUTH.y, 0) * panel.s
	if want != null:
		level = int(want.data["level"])
		player.move_to(player.pos.lerp(mouth_w, 1.0 - exp(-dt * 14.0)), dt)
		if not _bot_blow and now >= want.t_hit + randfn(0.0, (1.0 - player.skill) * 0.1):
			_bot_blow = true
			player.set_trig(true)
	elif _bot_blow:
		_bot_blow = false
		player.set_trig(false)
