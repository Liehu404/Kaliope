class_name StagePanel
extends Node3D
## 面板：一个玩家的一栏。底板是海报风平行四边形，硬投影，玩家色描边。
## 乐器画在面板里（Inst 子节点），坐标原点在面板中心，单位是米。

const SKEW := 0.16

var player: Player
var size := Vector2(3.0, 4.2)
var inst: Inst
var plate: MeshInstance3D
var shadow: MeshInstance3D
var border: MeshInstance3D
var strip: MeshInstance3D
var badge: MeshInstance3D
var title: Label3D
var sub: Label3D
var _flash := 0.0
var _plate_mat := ShaderMaterial.new()
var _hit_age := 2.0
var _border_mat: StandardMaterial3D
var s := 1.0                    # 面板整体缩放，人多时变小；乐器按设计尺寸 3.0×4.2 画


func setup(p: Player, sz: Vector2) -> void:
	player = p
	size = sz
	var w := sz.x
	var h := sz.y
	shadow = Mat.mesh(self, Geo.slab(w, h, 0.05, SKEW * h), Mat.flat(Color(0.05, 0.03, 0.12, 0.85)), Vector3(0.1, -0.1, -0.2))
	_border_mat = Mat.flat(p.color, 1.0)
	border = Mat.mesh(self, Geo.slab(w + 0.12, h + 0.12, 0.05, SKEW * h), _border_mat, Vector3(0, 0, -0.14))
	_plate_mat.shader = preload("res://shaders/panel.gdshader")
	plate = Mat.mesh(self, Geo.slab(w, h, 0.05, SKEW * h), _plate_mat, Vector3(0, 0, -0.1))
	strip = Mat.mesh(self, Geo.slab(w * 0.94, 0.5, 0.05, SKEW * 0.5), Mat.flat(p.color, 1.0), Vector3(SKEW * h * 0.5 * 0.88, h * 0.5 - 0.34, -0.05))
	badge = Mat.mesh(self, Geo.shape_mesh(p.shape, 0.2, 0.1), Mat.toon(Color.WHITE, -1, 2.0, true), Vector3(-w * 0.5 + 0.55, h * 0.5 - 0.34, 0.1))
	title = Geo.label(self, "", 0.26, Color.WHITE, "cn", Vector3(-w * 0.5 + 0.9, h * 0.5 - 0.34, 0.1), 6)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.outline_modulate = Color(0.08, 0.06, 0.17)
	scale = Vector3.ONE * 0.01


func appear(delay: float = 0.0) -> void:
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_property(self, "scale", Vector3.ONE * s, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 换乐器：旧乐器淡出缩小，新乐器弹入。
func set_instrument(new_inst: Inst, title_text: String, cls_color: Color) -> void:
	if inst != null:
		var old := inst
		old.retire()
		var tw := create_tween()
		tw.tween_property(old, "scale", Vector3.ZERO, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.tween_callback(old.queue_free)
	inst = new_inst
	if inst != null:
		add_child(inst)
		inst.scale = Vector3.ONE * 0.01
		var tw2 := create_tween()
		tw2.tween_interval(0.2)
		tw2.tween_property(inst, "scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	title.text = title_text
	title.modulate = Color.WHITE
	flash_class(cls_color)


func flash_class(c: Color) -> void:
	_flash = 1.0
	strip.material_override.albedo_color = c


func strike(pos: Vector2, strength: float) -> void:
	_hit_age = 0.0
	_plate_mat.set_shader_parameter("origin", pos)
	_plate_mat.set_shader_parameter("strength", strength)
	_flash = strength


func local_of(world: Vector3) -> Vector2:
	var l := (world - global_position) / s
	return Vector2(l.x, l.y)


func contains(world: Vector3, margin: float = 0.15) -> bool:
	var l := local_of(world)
	return absf(l.x) <= size.x * 0.5 + margin and absf(l.y) <= size.y * 0.5 + margin


func _process(dt: float) -> void:
	_flash = maxf(0.0, _flash - dt * 2.0)
	_hit_age = minf(_hit_age + dt, 2.0)
	_plate_mat.set_shader_parameter("hit_age", _hit_age)
	var pulse := G.beat_pulse * 0.06
	border.scale = Vector3(1.0 + pulse, 1.0 + pulse * 0.6, 1.0)
	_border_mat.albedo_color = player.color.lerp(Color.WHITE, G.beat_pulse * 0.25 + _flash * 0.5)
