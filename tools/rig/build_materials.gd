extends SceneTree
## 生成乐手和乐器共用的材质到 assets/band/materials/*.tres。材质名与 Blender 里的材质名一一对应，
## Performer 按名字替换 GLB 自带材质。运行：
##   godot --headless --path . --script res://tools/rig/build_materials.gd

const SURFACE := preload("res://shaders/stage_surface.gdshader")
const MIRROR := preload("res://shaders/stage_mirror.gdshader")
const DIR := "res://assets/band/materials/"

## 名称 → [色, 光泽, 金属, 边缘光, 其他参数]。颜色是 sRGB。
const SPECS := {
	"skin": {"tint": "E9C2A8", "gloss": 0.50, "sss": 0.9, "rim_gain": 0.8},
	"cloth_a": {"tint": "F1E9F5", "use_role": 0.40, "gloss": 0.18, "sheen": 0.8, "wrap": 0.55},
	"cloth_b": {"tint": "2B2560", "gloss": 0.20, "sheen": 0.6, "wrap": 0.5, "pal_slot": 3.0, "pal_amount": 0.08},
	"accent": {"tint": "54D0EC", "use_role": 1.0, "gloss": 0.35, "sheen": 0.4, "wrap": 0.5},
	"hair": {"tint": "211A3D", "gloss": 0.70, "spec_gain": 1.3, "rim_gain": 1.3},
	"shoe": {"tint": "FAF2E8", "gloss": 0.55},
	"sole": {"tint": "B7ADD6", "gloss": 0.30},
	"dark": {"tint": "17102E", "gloss": 0.65, "spec_gain": 1.2},
	"glow": {"tint": "FECB7A", "emit": 1.2, "gloss": 0.2},
	"paint": {"tint": "54D0EC", "use_role": 1.0, "gloss": 0.92, "spec_gain": 1.5},
	"paint2": {"tint": "FAF2E8", "gloss": 0.85, "spec_gain": 1.2},
	"cream": {"tint": "FAF2E8", "gloss": 0.55},
	"metal": {"tint": "E4DFF2", "gloss": 0.95, "metal": 1.0, "spec_gain": 1.3},
	"wood": {"tint": "D8A874", "gloss": 0.6},
	"rubber": {"tint": "2A2347", "gloss": 0.15},
}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for key: String in SPECS:
		var m := ShaderMaterial.new()
		m.shader = SURFACE
		m.resource_name = key
		var spec: Dictionary = SPECS[key]
		for param: String in spec:
			var v: Variant = spec[param]
			m.set_shader_parameter(param, Color(v) if param == "tint" else v)
		if key != "glow":
			var mirror := ShaderMaterial.new()
			mirror.shader = MIRROR
			for param: String in spec:
				var v2: Variant = spec[param]
				mirror.set_shader_parameter(param, Color(v2) if param == "tint" else v2)
			m.next_pass = mirror
		var err := ResourceSaver.save(m, DIR + key + ".tres")
		print(key, " ", "ok" if err == OK else "error %d" % err)
	quit()
