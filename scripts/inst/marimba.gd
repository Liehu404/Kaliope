class_name Marimba
extends Inst
## 木琴（9.7）。一排彩色琴键，难度 2 用 5 个，难度 3 用 7 个。挥到哪个键就敲哪个键，一下一个音。
## 每个键对应当前和弦调内的一个音；偏早音偏高，偏晚音偏低（由 Judge 的音分处理）。

var keys: Array[Dictionary] = []     # {node, mat, idx, sink, w}
var _n := 5
const DEG5 := [0, 2, 3, 4, 6]


func build() -> void:
	_n = 7 if int(info.get("difficulty", 2)) >= 3 else 5
	var span := 2.7
	var w := span / _n
	for i in _n:
		var idx: int = DEG5[i] if _n == 5 else i
		var node := Node3D.new()
		var h := 1.5 + 0.12 * (_n - 1 - i) if false else 1.35 + 0.1 * i
		node.position = Vector3(-span * 0.5 + w * (i + 0.5), -0.55 + h * 0.5 - 0.55, 0)
		add_child(node)
		var hue := Color.from_hsv(fmod(0.78 + i * 0.1, 1.0), 0.62, 1.0)
		var mat := Mat.toon(hue, -1, 3.0)
		var mi := Mat.mesh(node, Geo.box(w * 0.86, h, 0.22), mat)
		keys.append({"node": node, "mat": mat, "idx": idx, "sink": 0.0, "w": w, "h": h, "base_y": node.position.y, "cx": node.position.x})
	for i in 2:
		Mat.mesh(self, Geo.box(span + 0.2, 0.07, 0.12), Mat.flat(Color(1, 1, 1, 0.9)), Vector3(0, -0.9 + i * 1.0, -0.12))


func key_at(h: Vector2, snap: float) -> int:
	var best := -1
	var bd := 1e9
	for i in keys.size():
		var k: Dictionary = keys[i]
		var half_w: float = k["w"] * 0.5 + snap
		var dx := absf(h.x - float(k["cx"]))
		if dx <= half_w and h.y > -1.7 and h.y < 1.7 and dx < bd:
			bd = dx
			best = i
	return best


func key_of_idx(idx: int) -> int:
	for i in keys.size():
		if keys[i]["idx"] == idx:
			return i
	return 0


func note_of(i: int, bar: int) -> int:
	return Notes.ladder_note(bar, int(keys[i]["idx"]), "marimba")


func target_spec(ev: Dictionary) -> Dictionary:
	var i := key_of_idx(int(ev.get("key", 0)))
	var k: Dictionary = keys[i]
	return {"kind": "ball", "pos": Vector2(float(k["cx"]), float(k["base_y"]) + float(k["h"]) * 0.5 + 0.35), "radius": 0.24, "data": {"key": i}}


func on_swing(power: float) -> void:
	var now := now_t()
	var ki := key_at(hand, 0.1 if player.kind != "bot" else 0.4)
	if ki < 0:
		return
	keys[ki]["sink"] = 1.0
	var pred := func(t: Target) -> bool: return int(t.data.get("key", -1)) == ki
	var t := nearest(now, pred)
	if t != null:
		resolve(t, now, power, "marimba_%d" % int(t.ev["note"]))
		return
	ghost_note("marimba_%d" % note_of(ki, maxi(Clock.bar, 1)))


func bot_do(t: Target) -> void:
	player.fire_swing(randf_range(0.5, 0.9))


func step(_now: float, dt: float) -> void:
	var hv := key_at(hand, 0.0) if player.active else -1
	for i in keys.size():
		var k: Dictionary = keys[i]
		k["sink"] = maxf(0.0, k["sink"] - dt * 5.0)
		var node: Node3D = k["node"]
		node.position.y = float(k["base_y"]) - 0.12 * k["sink"] + (0.05 if i == hv else 0.0)
		var chord_idx := int(k["idx"])
		var is_chord := chord_idx == 0 or chord_idx == 2 or chord_idx == 4
		(k["mat"] as ShaderMaterial).set_shader_parameter("boost", (1.0 if is_chord else 0.78) + k["sink"] * 0.5)
		(k["mat"] as ShaderMaterial).set_shader_parameter("flash", k["sink"] * 0.4)
