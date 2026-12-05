extends SceneTree
## 把骨架定义和乐器位置导出成 JSON，供 Blender 建模脚本读取，两边不各写一份数字。
## 运行：godot --headless --path . --script res://tools/rig/dump_spec.gd

const Spec := preload("res://scripts/rig/rig_spec.gd")
const Defs := preload("res://tools/rig/role_defs.gd")


func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _initialize() -> void:
	var bones := []
	for b: Array in Spec.BONES:
		bones.append({"name": b[0], "parent": b[1], "offset": _v(b[2])})
	var roles := {}
	for role in Spec.ROLES:
		var n: Array = Defs.neck(role) if role in ["guitar", "bass"] else []
		roles[role] = {
			"hips_y": Defs.hips_y(role),
			"neck": [_v(n[0]), _v(n[1])] if not n.is_empty() else [],
			"body_center": _v(Defs.body_center(role)) if role in ["guitar", "bass"] else [],
		}
	var pads := {}
	for key: String in Defs.PADS:
		pads[key] = _v(Defs.PADS[key])
	var out := {"bones": bones, "roles": roles, "pads": pads, "kick": _v(Defs.KICK),
		"head_radius": Spec.HEAD_RADIUS, "head_center": _v(Spec.HEAD_CENTER)}
	var f := FileAccess.open("res://tools/blender/rig.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	print("rig.json written")
	quit()
