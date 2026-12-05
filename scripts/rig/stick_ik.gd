@tool
class_name StickIK
extends SkeletonModifier3D
## 双骨 IK。手臂和腿的目标是人物 Rig 节点下的 Marker3D，动画移动 Marker，骨骼随之解算，
## 所以关键帧只需要摆控制器，不用逐根骨头对手。放在动画之后执行。
##
## 手和脚可以跟随一根锚骨（例如吉他手的双手跟着胸腔），这样躯干摇摆时手始终在琴上。
## offsets 由 Performer 每帧写入，用来叠加滑把位这类随音高变化的位移，不会和动画轨道互相覆盖。

const Spec := preload("res://scripts/rig/rig_spec.gd")

## 相对 Skeleton3D 的控制器节点路径。
@export var rig_path := NodePath("../Rig")
## 手跟随的骨骼，留空表示手固定在人物空间（鼓、键盘）。
@export var hand_anchor := ""
@export var foot_anchor := ""
@export_range(0.0, 1.0) var arm_r := 1.0
@export_range(0.0, 1.0) var arm_l := 1.0
@export_range(0.0, 1.0) var leg_r := 1.0
@export_range(0.0, 1.0) var leg_l := 1.0

## 肢体键 → 人物空间里叠加到目标上的位移。
var offsets := {}
var _index := {}


func _bone(sk: Skeleton3D, bone: String) -> int:
	if not _index.has(bone):
		_index[bone] = sk.find_bone(bone)
	return _index[bone]


func _apply_layers(sk: Skeleton3D, rig: Node) -> void:
	for bone: String in Spec.LAYER_BONES:
		var idle: Node3D = rig.get_node_or_null("Idle" + bone)
		var hit: Node3D = rig.get_node_or_null("Hit" + bone)
		var i := _bone(sk, bone)
		if idle == null or hit == null or i < 0:
			continue
		sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i) * idle.quaternion * hit.quaternion)
		if bone == "Hips":
			sk.set_bone_pose_position(i, sk.get_bone_pose_position(i) + idle.position + hit.position)


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var rig := sk.get_node_or_null(rig_path)
	if rig == null:
		return
	_apply_layers(sk, rig)
	var inverse := sk.global_transform.affine_inverse()
	var hand_m := _anchor(sk, hand_anchor)
	var foot_m := _anchor(sk, foot_anchor)
	for limb: Array in Spec.LIMBS:
		var weight: float = get(limb[0])
		if weight > 0.001:
			_solve(sk, rig, inverse, limb, weight, foot_m if str(limb[0]).begins_with("leg") else hand_m)


## 锚骨相对静止姿态的位移。锚骨在静止姿态时是单位变换。
func _anchor(sk: Skeleton3D, bone: String) -> Transform3D:
	var i := _bone(sk, bone) if bone != "" else -1
	if i < 0:
		return Transform3D.IDENTITY
	return sk.get_bone_global_pose(i) * sk.get_bone_global_rest(i).affine_inverse()


func _solve(sk: Skeleton3D, rig: Node, inverse: Transform3D, limb: Array, weight: float, follow: Transform3D) -> void:
	var root_i := _bone(sk, limb[1])
	var mid_i := _bone(sk, limb[2])
	var end_i := _bone(sk, limb[3])
	var target: Node3D = rig.get_node_or_null(limb[4])
	var pole: Node3D = rig.get_node_or_null(limb[5])
	if root_i < 0 or mid_i < 0 or end_i < 0 or target == null or pole == null:
		return
	var upper := sk.get_bone_rest(mid_i).origin.length()
	var lower := sk.get_bone_rest(end_i).origin.length()
	var root_at := sk.get_bone_global_pose(root_i).origin
	var goal: Vector3 = follow * (inverse * target.global_position) + offsets.get(limb[0], Vector3.ZERO)
	var hint: Vector3 = follow * (inverse * pole.global_position) - root_at
	var solved := RigMath.two_bone(root_at, goal, upper, lower, hint)
	var parent_q := sk.get_bone_global_pose(sk.get_bone_parent(root_i)).basis.get_rotation_quaternion()
	var upper_q := parent_q.inverse() * RigMath.aim_down(solved[0] - root_at)
	sk.set_bone_pose_rotation(root_i, sk.get_bone_pose_rotation(root_i).slerp(upper_q, weight))
	var upper_global := sk.get_bone_global_pose(root_i).basis.get_rotation_quaternion()
	var lower_q := upper_global.inverse() * RigMath.aim_down(solved[1] - solved[0])
	sk.set_bone_pose_rotation(mid_i, sk.get_bone_pose_rotation(mid_i).slerp(lower_q, weight))
	# 手和脚压平：抵消前臂或小腿的倾斜，手里的东西和脚下的地面都保持与人物同向。
	var lower_global := sk.get_bone_global_pose(mid_i).basis.get_rotation_quaternion()
	sk.set_bone_pose_rotation(end_i, sk.get_bone_pose_rotation(end_i).slerp(lower_global.inverse(), weight))
