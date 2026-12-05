@tool
class_name GlassPanel
extends ColorRect
## 毛玻璃面板。圆角、外圈投影的宽度用画布像素书写，这里乘上窗口缩放再交给着色器，
## 所以窗口是 1280×720 还是 1920×1080，面板和脚本里画的内容都对得上。
## 节点矩形比可见面板每边大 pad，多出来的部分画投影。

@export var radius := 28.0
## 面板外圈留给投影的宽度。
@export var pad := 40.0
@export_range(0.0, 1.0) var tint := 0.64
@export_range(0.0, 2.0) var rim := 1.0
@export_range(0.0, 1.0) var shadow := 0.55
## 不为空时，面板每帧贴着这个控件，四周多留 margin。用来给一组按钮垫一块玻璃。
@export var follow: NodePath
@export var margin := 10.0


## 把可见面板放到 rect（画布坐标）。
func place(rect: Rect2) -> void:
	position = rect.position - Vector2(pad, pad)
	size = rect.size + Vector2(pad, pad) * 2.0


func _process(_dt: float) -> void:
	if not follow.is_empty():
		var target := get_node_or_null(follow) as Control
		if target != null and target.is_visible_in_tree():
			var r := target.get_global_rect().grow(margin)
			place(Rect2(r.position - get_parent_control_offset(), r.size))
			visible = true
		else:
			visible = false
	var m := material as ShaderMaterial
	if m == null:
		return
	var s := 1.0
	if is_inside_tree() and not Engine.is_editor_hint():
		s = get_viewport().get_final_transform().get_scale().x
	m.set_shader_parameter("radius", radius * s)
	m.set_shader_parameter("pad", pad * s)
	m.set_shader_parameter("tint_amount", tint)
	m.set_shader_parameter("rim_strength", rim)
	m.set_shader_parameter("shadow_strength", shadow)


func get_parent_control_offset() -> Vector2:
	var parent := get_parent() as Control
	return parent.get_global_rect().position if parent != null else Vector2.ZERO
