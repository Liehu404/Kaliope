class_name Post
extends CanvasLayer
## 后处理层：一个全屏 ColorRect 吃 screen texture，做色差、暗角、四角半调、颗粒、闪白。

var rect: ColorRect
var mat: ShaderMaterial
var _t := 0.0


func _ready() -> void:
	layer = 50
	rect = ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/post.gdshader")
	rect.material = mat
	add_child(rect)


func _process(dt: float) -> void:
	_t += dt
	mat.set_shader_parameter("T", _t)
	mat.set_shader_parameter("aberration", G.aberration)
	mat.set_shader_parameter("flash", G.flash)
	mat.set_shader_parameter("res", get_viewport().get_visible_rect().size)
