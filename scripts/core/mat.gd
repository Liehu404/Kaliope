class_name Mat
extends RefCounted
## 材质工厂：三渲二主材质（带墨线 next_pass）、纯色发光材质。

const TOON := preload("res://shaders/toon.gdshader")
const OUTLINE := preload("res://shaders/outline.gdshader")
const SHADE := Color("2A0F5C")


## col：基色；pal_idx >= 0 时改用全局色板（0..4，5 为强调色），随段落一起换色。
static func toon(col: Color = Color.WHITE, pal_idx: int = -1, outline: float = 3.0,
		radial: bool = false, line: Color = Color("14102B")) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("base", col)
	m.set_shader_parameter("shade_tint", col.lerp(SHADE, 0.6))
	m.set_shader_parameter("pal_idx", pal_idx)
	if outline > 0.0:
		m.next_pass = ink(outline, radial, line)
	return m


static func ink(width: float = 3.0, radial: bool = false, line: Color = Color("14102B")) -> ShaderMaterial:
	var o := ShaderMaterial.new()
	o.shader = OUTLINE
	o.set_shader_parameter("width", width)
	o.set_shader_parameter("radial", radial)
	o.set_shader_parameter("line_color", line)
	return o


## 不受光的纯色。boost > 1 时超出 1 的部分会被辉光吃掉。add 为真时用叠加混合。
static func flat(col: Color, boost: float = 1.0, add: bool = false, no_depth: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r * boost, col.g * boost, col.b * boost, col.a)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if col.a < 0.999 or add:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if add:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if no_depth:
		m.no_depth_test = true
	return m


static func set_flash(m: ShaderMaterial, v: float, col: Color = Color.WHITE) -> void:
	m.set_shader_parameter("flash", v)
	m.set_shader_parameter("flash_color", col)


static func mesh(parent: Node, m: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
