class_name Post
extends CanvasLayer

@onready var mat: ShaderMaterial = $ScreenEffects.material

var _flash := -1.0


func _process(_dt: float) -> void:
	# 闪光值稳定时（大多数帧）不下发，减少跨线程参数写
	if G.flash != _flash:
		_flash = G.flash
		mat.set_shader_parameter("flash", G.flash)
