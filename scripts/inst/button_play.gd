class_name ButtonPlay
extends Inst
## 按钮演奏（9.8，保底）。环合拢时按一下。播放该槽位当前目标事件对应的音，没有力度和位置表现力。
## 偏早偏晚体现在音高和滤波上，由 Judge 的结果统一处理。

var btn_node: Node3D
var _mat: ShaderMaterial
var _sink := 0.0


func build() -> void:
	_mat = Mat.toon(color, -1, 3.0, true)
	btn_node = Node3D.new()
	btn_node.position = Vector3(0, -0.35, 0)
	add_child(btn_node)
	Mat.mesh(btn_node, Geo.disc(0.62, 0.3), _mat)
	Mat.mesh(btn_node, Geo.ring(0.64, 0.56), Mat.flat(Color.WHITE), Vector3(0, 0, 0.16))
	var hint := Geo.label(btn_node, "按", 0.5, Color.WHITE, "cn", Vector3(0, 0, 0.2), 8)
	hint.outline_modulate = Color(0.08, 0.06, 0.17)


func target_spec(_ev: Dictionary) -> Dictionary:
	return {"kind": "ball", "pos": Vector2(0, -0.35), "radius": 0.34}


func on_swing(power: float) -> void:
	var now := now_t()
	_sink = 1.0
	var t := nearest(now)
	if t != null:
		resolve(t, now, 0.7, sample_for(t.ev))
		return
	var cur := Clock.ladder(Clock.chord_at(maxi(Clock.bar, 1)))
	ghost_note("bass_%d" % (int(cur[0]) + Notes.oct("bass")))


func step(_now: float, dt: float) -> void:
	_sink = maxf(0.0, _sink - dt * 6.0)
	btn_node.position.z = -0.15 * _sink
	btn_node.scale = Vector3.ONE * (1.0 - 0.08 * _sink + G.beat_pulse * 0.025)
