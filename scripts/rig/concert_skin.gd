@tool
extends MeshInstance3D
## 从共享 GLB 取出蒙皮网格，用骨骼名称绑定到场景中的可编辑骨架。
@export var character: PackedScene:
	set(value):
		character = value
		if is_inside_tree():
			_bind_character()

## Generated from the role poses used to sculpt the corrective shapes.
@export var pose_references: Dictionary
const SkinLook := preload("res://shaders/frog_skin.gdshader")

@export_enum("Gold", "Rose", "Liquid", "Ink") var appearance := 0:
	set(value):
		appearance = value
		if mesh:
			_apply_appearance()

var _correctives: Array[Array] = []


func _ready() -> void:
	_bind_character()

func _bind_character() -> void:
	if not character:
		return
	var source := character.instantiate()
	var bodies := source.find_children("*", "MeshInstance3D", true, false)
	if not bodies.is_empty():
		var imported := bodies[0] as MeshInstance3D
		mesh = imported.mesh
		var donor := imported.get_node(imported.skeleton) as Skeleton3D
		var bindings := imported.skin.duplicate() as Skin
		for i in bindings.get_bind_count():
			if bindings.get_bind_name(i) == &"":
				bindings.set_bind_name(i, donor.get_bone_name(bindings.get_bind_bone(i)))
		skin = bindings
		_apply_appearance()
		_correctives.clear()
		var editable := get_node(skeleton) as Skeleton3D
		var skinned_mesh := mesh as ArrayMesh
		for i in skinned_mesh.get_blend_shape_count():
			var shape := skinned_mesh.get_blend_shape_name(i)
			if pose_references.has(shape):
				var reference: Array = pose_references[shape]
				var bone := editable.find_bone(reference[0])
				if bone >= 0:
					_correctives.append([i, bone, _rotation_vector(reference[1])])
	source.free()


func _apply_appearance() -> void:
	for i in mesh.get_surface_count():
		var original := mesh.surface_get_material(i) as BaseMaterial3D
		var material := ShaderMaterial.new()
		material.shader = SkinLook
		material.set_shader_parameter("appearance", appearance)
		material.set_shader_parameter("painted", original.albedo_texture)
		material.set_shader_parameter("face_surface", original.resource_name == "PaintedFace")
		set_surface_override_material(i, material)


func update_correctives(rig: Skeleton3D, enabled: bool) -> void:
	for correction: Array in _correctives:
		var target: Vector3 = correction[2]
		var pose := _rotation_vector(rig.get_bone_pose_rotation(correction[1]))
		var alignment := pose.normalized().dot(target.normalized())
		var amount := clampf(pose.dot(target) / maxf(0.001, target.length_squared()), 0.0, 1.0)
		var weight := smoothstep(0.25, 0.75, alignment) * amount if enabled else 0.0
		set_blend_shape_value(correction[0], weight)


## Quaternion logarithm as an axis times its signed rotation angle.
func _rotation_vector(rotation: Quaternion) -> Vector3:
	var q := -rotation if rotation.w < 0.0 else rotation
	var axis := Vector3(q.x, q.y, q.z)
	var length := axis.length()
	return axis * (2.0 * atan2(length, q.w) / length) if length > 0.00001 else Vector3.ZERO
