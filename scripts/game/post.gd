class_name Post
extends CanvasLayer

@onready var mat: ShaderMaterial = $ScreenEffects.material


func _process(_dt: float) -> void:
	mat.set_shader_parameter("flash", G.flash)
