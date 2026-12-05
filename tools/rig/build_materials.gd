extends SceneTree
## 生成乐手和乐器共用的材质到 assets/band/materials/*.tres。材质名与 Blender 里的材质名一一对应，
## Performer 按名字替换 GLB 自带材质。运行：
##   godot --headless --path . --script res://tools/rig/build_materials.gd

const SURFACE := preload("res://shaders/stage_surface.gdshader")
const INSTRUMENT := preload("res://shaders/instrument_pbr.gdshader")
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
}

const INSTRUMENTS := {
	"paint": {"tint": Color(0.34, 0.56, 0.52), "roughness": 0.37, "metallic": 0.025, "coat": 0.30, "finish": 0, "use_role": 0.52},
	"paint2": {"tint": Color(0.79, 0.73, 0.63), "roughness": 0.55, "coat": 0.10, "finish": 3},
	"cream": {"tint": Color(0.86, 0.81, 0.70), "roughness": 0.50, "metallic": 0.01, "coat": 0.10, "finish": 3},
	"dark": {"tint": Color(0.11, 0.114, 0.118), "roughness": 0.54, "metallic": 0.035, "finish": 3},
	"metal": {"tint": Color(0.71, 0.74, 0.76), "roughness": 0.29, "metallic": 0.90, "finish": 2},
	"wood": {"tint": Color(0.46, 0.30, 0.18), "roughness": 0.58, "coat": 0.06, "finish": 1},
	"rubber": {"tint": Color(0.15, 0.15, 0.16), "roughness": 0.81, "finish": 4},
	"glow": {"tint": Color(0.92, 0.69, 0.35), "roughness": 0.49, "finish": 3, "emit": 0.64},
}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	for key: String in SPECS.keys() + INSTRUMENTS.keys():
		var instrument := INSTRUMENTS.has(key)
		var m := ShaderMaterial.new()
		m.shader = INSTRUMENT if instrument else SURFACE
		m.resource_name = key
		var spec: Dictionary = INSTRUMENTS[key] if instrument else SPECS[key]
		for param: String in spec:
			var v: Variant = spec[param]
			m.set_shader_parameter(param, Color(v) if param == "tint" and v is String else v)
		if not instrument:
			var mirror := ShaderMaterial.new()
			mirror.shader = MIRROR
			for param: String in spec:
				var v2: Variant = spec[param]
				mirror.set_shader_parameter(param, Color(v2) if param == "tint" else v2)
			m.next_pass = mirror
		var err := ResourceSaver.save(m, DIR + key + ".tres")
		print(key, " ", "ok" if err == OK else "error %d" % err)
	quit()
