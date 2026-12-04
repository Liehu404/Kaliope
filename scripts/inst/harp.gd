class_name Harp
extends Inst
## 竖琴（9.2）。7 根弦，上高下低。手在激活区内上下划过琴弦：划过一根弦就响一根。
## 判定：拨单弦（圆球落在弦上）要划过那根弦；刮奏（竖条加箭头）看划动的第一根弦时刻。

const N := 7
const Y0 := -1.45
const DY := 0.4
const HALF_W := 1.25

var strings: Array[MeshInstance3D] = []
var amps: Array[float] = []
var mats: Array[StandardMaterial3D] = []
var _prev_y := 0.0
var _prev_ok := false
var _stroke_dir := 0
var _stroke_t := -9.0
var _stroke: Dictionary = {}
var _sweep_bot: Dictionary = {}


func build() -> void:
	for i in N:
		var m := Mat.flat(Color.WHITE)
		mats.append(m)
		var bar := Mat.mesh(self, Geo.box(HALF_W * 2.0, 0.045, 0.05), m, Vector3(0, Y0 + i * DY, 0))
		strings.append(bar)
		amps.append(0.0)
	var frame := Mat.toon(color, -1, 3.0)
	Mat.mesh(self, Geo.box(0.16, N * DY + 0.5, 0.2), frame, Vector3(-HALF_W - 0.1, Y0 + (N - 1) * DY * 0.5, 0))
	Mat.mesh(self, Geo.box(0.16, N * DY + 0.5, 0.2), frame, Vector3(HALF_W + 0.1, Y0 + (N - 1) * DY * 0.5, 0))


func sy(i: int) -> float:
	return Y0 + i * DY


func is_chord_string(i: int) -> bool:
	return i == 0 or i == 2 or i == 4


func target_spec(ev: Dictionary) -> Dictionary:
	if ev["type"] == "sweep":
		var a := int(ev["from"])
		var b := int(ev["to"])
		var d := 1.0 if b >= a else -1.0
		return {"kind": "sweep", "pos": Vector2(0, sy(a)), "radius": 0.2, "length": absf(sy(b) - sy(a)),
				"dir": d, "vertical": true, "data": {"from": a, "to": b, "dir": int(d)}}
	return {"kind": "ball", "pos": Vector2(0, sy(int(ev["string"]))), "radius": 0.26, "data": {"string": int(ev["string"])}}


func string_at(y: float) -> int:
	var i := roundi((y - Y0) / DY)
	return clampi(i, 0, N - 1)


func step(now: float, dt: float) -> void:
	_bot_motion(now, dt)
	hand = panel.local_of(player.pos)
	var in_zone := player.active and absf(hand.x) <= HALF_W + 0.3 and hand.y > Y0 - 0.5 and hand.y < sy(N - 1) + 0.5
	if in_zone and _prev_ok and dt > 0.0:
		var spd := absf(hand.y - _prev_y) / dt
		if spd > 1.1:
			_cross(_prev_y, hand.y, now)
	_prev_ok = in_zone
	_prev_y = hand.y
	for i in N:
		amps[i] = maxf(0.0, amps[i] - dt * 2.2)
		var m: StandardMaterial3D = mats[i]
		var chord_k := 1.0 if is_chord_string(i) else 0.55
		var c := color.lerp(Color.WHITE, 0.5 + 0.5 * amps[i])
		var near := absf(hand.y - sy(i)) < 0.14 and player.active
		m.albedo_color = Color(c.r, c.g, c.b, 1.0) * (chord_k + (0.5 if near else 0.0) + amps[i])
		m.albedo_color.a = 1.0
		strings[i].position.y = sy(i) + sin(Clock.t * 70.0 + i) * amps[i] * 0.035
		strings[i].scale.y = 1.0 + amps[i] * 1.6 + (0.7 if is_chord_string(i) else 0.0)


func _cross(y0: float, y1: float, now: float) -> void:
	var a := (y0 - Y0) / DY
	var b := (y1 - Y0) / DY
	var up := b > a
	var i0 := ceili(minf(a, b))
	var i1 := floori(maxf(a, b))
	var order: Array = range(i0, i1 + 1)
	if not up:
		order.reverse()
	for i in order:
		if i < 0 or i >= N:
			continue
		var new_stroke := (up and _stroke_dir != 1) or (not up and _stroke_dir != -1) or now - _stroke_t > 0.35
		if new_stroke:
			_stroke_dir = 1 if up else -1
			_stroke = {}
			_start_stroke(i, now)
		_stroke_t = now
		_play_string(i, now)


func _start_stroke(first: int, now: float) -> void:
	var pred := func(t: Target) -> bool:
		return t.ev["type"] == "sweep" and int(t.data.get("dir", 0)) == _stroke_dir and absi(int(t.data["from"]) - first) <= 1
	var t := nearest(now, pred)
	if t != null:
		var res := resolve(t, now, clampf(player.vel.length() / 10.0, 0.3, 1.0), "", 0.0, 0.0)
		_stroke = res
		_stroke["t_hit"] = t.t_hit


func _play_string(i: int, now: float) -> void:
	var bar := maxi(Clock.bar, 1)
	var note := "harp_%d" % Notes.ladder_note(bar, i, "harp")
	amps[i] = 1.0
	var wp := global_position + Vector3(0, sy(i), 0.2) * panel.s
	if not _stroke.is_empty() and _stroke.get("tier", "miss") != "miss":
		var res := _stroke
		var at := maxf(now, float(_stroke["t_hit"]))
		Sfx.play_at(at, note, Sfx.lin(0.9 * float(res["vol"]) * game.slot_mix(slot, player)), float(res["cents"]), game.bus_for(player, res["bus"]))
		return
	var pred := func(t: Target) -> bool: return t.ev["type"] == "pluck" and int(t.data.get("string", -1)) == i
	var t := nearest(now, pred)
	if t != null:
		resolve(t, now, clampf(player.vel.length() / 10.0, 0.3, 1.0), note)
		return
	if Sfx.ghost_ok("h%d" % player.id, floori(Clock.beat * 2.0)):
		Sfx.play(note, Sfx.lin(float(Judge.cfg["ghost_vol"]) * game.slot_mix(slot, player)), 0.0, game.bus_for(player, "Inst"))
	Fx.burst(wp, Color(1, 1, 1, 0.5), 1, 0.8, 0.06, 0.25)


func bot_do(t: Target) -> void:
	if t.ev["type"] == "sweep":
		var a := int(t.data["from"])
		var b := int(t.data["to"])
		_sweep_bot = {"t0": Clock.t, "y0": sy(a) - 0.25 * signf(sy(b) - sy(a)), "y1": sy(b) + 0.25 * signf(sy(b) - sy(a)), "dur": 0.28}
	else:
		var y := sy(int(t.data["string"]))
		_sweep_bot = {"t0": Clock.t, "y0": y + 0.3, "y1": y - 0.3, "dur": 0.1}


func _bot_motion(now: float, dt: float) -> void:
	if _sweep_bot.is_empty() or player.kind != "bot":
		return
	var k: float = (now - float(_sweep_bot["t0"])) / float(_sweep_bot["dur"])
	if k >= 1.2:
		_sweep_bot = {}
		return
	var y: float = lerpf(_sweep_bot["y0"], _sweep_bot["y1"], clampf(k, 0.0, 1.0))
	var w := panel.global_position + Vector3(0, y, 0) * panel.s
	w.x = panel.global_position.x
	player.move_to(w, dt)
