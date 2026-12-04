class_name AirDrum
extends Inst
## 空中鼓组（9.1）。难度 1：1 个鼓面，激活区内任意位置挥都算；2：左右 2 个；3：2×2 共 4 个。
## 鼓面编号沿用谱面：0 镲、1 嗵鼓、2 军鼓、3 底鼓。少于 4 个鼓面时，谱面的鼓合并到最近的鼓面上，声音仍按谱面。

var difficulty := 3
var pads: Array[Dictionary] = []     # {pos, r, node, mat, glow, sink, ids}
var _hover := -1


func build() -> void:
	difficulty = int(info.get("difficulty", 3))
	var layout: Array = []
	if difficulty <= 1:
		layout = [[Vector2(0, -0.35), 1.92, [0, 1, 2, 3]]]
	elif difficulty == 2:
		layout = [[Vector2(-0.72, -0.35), 1.0, [3, 1]], [Vector2(0.72, -0.35), 1.0, [2, 0]]]
	else:
		layout = [[Vector2(-0.68, 0.3), 0.98, [0]], [Vector2(0.68, 0.3), 0.98, [1]],
				[Vector2(-0.68, -0.98), 0.98, [2]], [Vector2(0.68, -0.98), 0.98, [3]]]
	for L in layout:
		var mat := Mat.toon(color, -1, 3.0, true)
		var node := Node3D.new()
		node.position = Vector3(L[0].x, L[0].y, 0.0)
		add_child(node)
		var disc := Mat.mesh(node, Geo.disc(L[1] * 0.5, 0.2), mat)
		var radius := float(L[1]) * 0.5
		var skin := ShaderMaterial.new()
		skin.shader = preload("res://shaders/drum_head.gdshader")
		skin.set_shader_parameter("lacquer", color)
		skin.set_shader_parameter("radius", radius)
		Mat.mesh(node, Geo.disc(radius, 0.035), skin, Vector3(0, 0, 0.12))
		var rim := Mat.mesh(node, Geo.ring(radius + 0.035, radius - 0.025), Mat.flat(G.PAPER), Vector3(0, 0, 0.14))
		rim.rotation.x = PI * 0.5
		var hardware := Mat.toon(G.PAPER, -1, 1.4, true)
		for lug in 8:
			var angle := TAU * lug / 8.0 + PI / 8.0
			var xy := Vector2.from_angle(angle) * (radius + 0.055)
			Mat.mesh(node, Geo.prism(6, 0.048, 0.10), hardware, Vector3(xy.x, xy.y, 0.07))
		if layout.size() > 1:
			Geo.label(node, ["A", "S", "D", "F"][pads.size()], 0.25, G.PAPER, "num", Vector3(0, -radius - 0.16, 0.15), 12)
		var gm := Mat.flat(Color(color.r, color.g, color.b, 0.0), 1.8, true)
		Mat.mesh(node, Geo.disc(L[1] * 0.58, 0.02), gm, Vector3(0, 0, -0.12))
		pads.append({"pos": L[0], "r": L[1] * 0.5, "node": node, "mat": mat, "gm": gm, "sink": 0.0, "ids": L[2], "disc": disc, "rim": rim, "skin": skin})
	_pad_icons()


func _pad_icons() -> void:
	# 每个鼓面中心的小标记，帮助不同鼓面区分：镲星形、嗵鼓三角、军鼓圆点、底鼓方块
	for p in pads:
		var ids: Array = p["ids"]
		if ids.size() > 1:
			continue
		var kind: String = ["star", "tri", "circle", "square"][ids[0]]
		Mat.mesh(p["node"], Geo.shape_mesh(kind, 0.13, 0.06), Mat.flat(Color(1, 1, 1, 0.85)), Vector3(0, 0, 0.14))


func pad_at(h: Vector2, snap: float = 0.0) -> int:
	if difficulty <= 1:
		return 0
	var best := -1
	var bd := 1e9
	for i in pads.size():
		var d := h.distance_to(pads[i]["pos"])
		if d <= pads[i]["r"] + snap and d < bd:
			bd = d
			best = i
	return best


func pad_for(ev_pad: int) -> int:
	for i in pads.size():
		if (pads[i]["ids"] as Array).has(ev_pad):
			return i
	return 0


func target_spec(ev: Dictionary) -> Dictionary:
	var i := pad_for(int(ev.get("pad", 3)))
	return {"kind": "ball", "pos": pads[i]["pos"], "radius": minf(0.3, pads[i]["r"] * 0.5), "data": {"pad": i}}


func on_swing(power: float) -> void:
	var now := now_t()
	var snap := 0.16 if player.kind != "bot" else 0.5
	var pi := pad_at(hand, snap)
	if pi < 0:
		return
	var pred := func(t: Target) -> bool: return int(t.data.get("pad", -1)) == pi
	var t := nearest(now, pred)
	_sink(pi, power)
	if t != null:
		resolve(t, now, power, Notes.sample("drums", t.ev))
		return
	var ids: Array = pads[pi]["ids"]
	ghost_note(Notes.DRUM[ids[0]])


func _sink(pi: int, power: float) -> void:
	pads[pi]["sink"] = 0.25 + 0.75 * power
	var node: Node3D = pads[pi]["node"]
	Fx.ring(node.global_position + Vector3(0, 0, 0.3), color.lerp(Color.WHITE, 0.4), 0.5 + 0.5 * power, 0.35, 0.05)


func bot_do(t: Target) -> void:
	player.fire_swing(randf_range(0.45, 0.95))


func step(_now: float, dt: float) -> void:
	var hv := pad_at(hand, 0.08) if player.active else -1
	for i in pads.size():
		var p: Dictionary = pads[i]
		p["sink"] = maxf(0.0, p["sink"] - dt * 5.0)
		(p["skin"] as ShaderMaterial).set_shader_parameter("hit", p["sink"])
		var node: Node3D = p["node"]
		node.position.z = -0.18 * p["sink"]
		node.scale = Vector3.ONE * (1.0 - 0.06 * p["sink"] + G.beat_pulse * 0.02)
		var a: float = 0.55 if i == hv else float(p["sink"]) * 0.6
		(p["gm"] as StandardMaterial3D).albedo_color = Color(color.r, color.g, color.b, a * 0.6)
	_hover = hv
