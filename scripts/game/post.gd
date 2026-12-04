class_name Post
extends CanvasLayer
## 后处理层：一个全屏 ColorRect 吃 screen texture，做色差、暗角、四角半调、颗粒、闪白。

@onready var mat: ShaderMaterial = $ScreenEffects.material

var _t := 0.0


func _process(dt: float) -> void:
	_t += dt
	mat.set_shader_parameter("T", _t)
	mat.set_shader_parameter("aberration", G.aberration)
	mat.set_shader_parameter("flash", G.flash)
	mat.set_shader_parameter("res", get_viewport().get_visible_rect().size)
