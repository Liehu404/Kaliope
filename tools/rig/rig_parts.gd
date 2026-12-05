extends RefCounted
## 火柴人骨架与几何的生成工具函数。只在 tools/rig/build_stick_band.gd 里使用。

const Spec := preload("res://scripts/rig/rig_spec.gd")
const STICK := preload("res://shaders/stick.gdshader")


static func material(tint: Color, tint_mix := 0.12, dark := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = STICK
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("tint_mix", tint_mix)
	m.set_shader_parameter("dark", dark)
	return m


static func skeleton(hips_y: float) -> Skeleton3D:
	var sk := Skeleton3D.new()
	sk.name = "Skeleton"
	for b: Array in Spec.BONES:
		sk.add_bone(b[0])
	for i in Spec.BONES.size():
		var b: Array = Spec.BONES[i]
		if b[1] != "":
			sk.set_bone_parent(i, sk.find_bone(b[1]))
		var origin: Vector3 = b[2]
		if b[0] == "Hips":
			origin.y = hips_y
		sk.set_bone_rest(i, Transform3D(Basis(), origin))
	sk.reset_bone_poses()
	return sk


## 骨骼静止姿态下在人物空间的位置。
static func rest_global(sk: Skeleton3D, bone: String) -> Vector3:
	return sk.get_bone_global_rest(sk.find_bone(bone)).origin


static func attach(sk: Skeleton3D, bone: String, label: String) -> BoneAttachment3D:
	var a := BoneAttachment3D.new()
	a.name = label
	a.bone_name = bone
	sk.add_child(a)
	return a


## 两点之间的胶囊。Y 轴对齐 a→b，两端各带半径 r 的圆头。
static func capsule(parent: Node, from: Vector3, to: Vector3, r: float, mat: Material,
		label := "Capsule", squash := Vector3.ONE) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	var len := from.distance_to(to)
	mesh.radius = r
	mesh.height = maxf(len + 2.0 * r, 2.0 * r + 0.001)
	mesh.radial_segments = 20
	mesh.rings = 6
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var axis := (to - from).normalized() if len > 0.0001 else Vector3.UP
	var basis := Basis(Quaternion(Vector3.UP, axis)) * Basis.from_scale(squash)
	mi.transform = Transform3D(basis, (from + to) * 0.5)
	parent.add_child(mi)
	return mi


static func sphere(parent: Node, at: Vector3, r: float, mat: Material, label := "Sphere",
		squash := Vector3.ONE) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(Basis.from_scale(squash), at)
	parent.add_child(mi)
	return mi


static func box(parent: Node, at: Vector3, size: Vector3, mat: Material, label := "Box",
		rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(Basis.from_euler(rot * (PI / 180.0)), at)
	parent.add_child(mi)
	return mi


## 圆柱，轴沿 axis（人物空间方向）。
static func cylinder(parent: Node, at: Vector3, radius: float, height: float, axis: Vector3,
		mat: Material, label := "Cylinder") -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 32
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), at)
	parent.add_child(mi)
	return mi


## 递归设置 owner，场景才能保存这些节点。
static func own(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		own(child, owner)
