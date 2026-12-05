class_name RigSpec
extends RefCounted
## 火柴人骨架定义。构建工具和运行时共用，骨骼名只在这里写一遍。
## 单位是米，人物朝 +Z（面向观众），所以角色的右手在 -X。所有骨骼的静止朝向都是单位旋转，
## 手臂和腿沿 -Y 向下，躯干沿 +Y 向上。这样 IK 只需要把 -Y 指向目标方向。

const ROLES: Array[String] = ["guitar", "bass", "keys", "drummer"]

## [骨骼, 父骨骼, 相对父骨骼的静止位置]
const BONES := [
	["Hips", "", Vector3(0, 0.90, 0)],
	["Spine", "Hips", Vector3(0, 0.10, 0)],
	["Chest", "Spine", Vector3(0, 0.22, 0)],
	["Neck", "Chest", Vector3(0, 0.21, 0)],
	["Head", "Neck", Vector3(0, 0.08, 0)],
	["UpperArmR", "Chest", Vector3(-0.19, 0.16, 0)],
	["ForeArmR", "UpperArmR", Vector3(0, -0.33, 0)],
	["HandR", "ForeArmR", Vector3(0, -0.31, 0)],
	["UpperArmL", "Chest", Vector3(0.19, 0.16, 0)],
	["ForeArmL", "UpperArmL", Vector3(0, -0.33, 0)],
	["HandL", "ForeArmL", Vector3(0, -0.31, 0)],
	["ThighR", "Hips", Vector3(-0.09, -0.03, 0)],
	["ShinR", "ThighR", Vector3(0, -0.44, 0)],
	["FootR", "ShinR", Vector3(0, -0.42, 0)],
	["ThighL", "Hips", Vector3(0.09, -0.03, 0)],
	["ShinL", "ThighL", Vector3(0, -0.44, 0)],
	["FootL", "ShinL", Vector3(0, -0.42, 0)],
]

## 画成圆头线段的骨段：[起点骨骼, 终点骨骼, 半径]
const SEGMENTS := [
	["Hips", "Spine", 0.052], ["Spine", "Chest", 0.052], ["Chest", "Neck", 0.046],
	["Neck", "Head", 0.028],
	["UpperArmR", "ForeArmR", 0.027], ["ForeArmR", "HandR", 0.024],
	["UpperArmL", "ForeArmL", 0.027], ["ForeArmL", "HandL", 0.024],
	["ThighR", "ShinR", 0.036], ["ShinR", "FootR", 0.030],
	["ThighL", "ShinL", 0.036], ["ShinL", "FootL", 0.030],
]

const HEAD_RADIUS := 0.105
const HEAD_CENTER := Vector3(0, 0.115, 0)

## IK 肢体：[键, 根骨骼, 中骨骼, 末端骨骼, 目标 Marker, 极向 Marker]
## 目标是 Rig 下 "Hit" 子节点：父节点由待机动画摆放，Hit 子节点由命中动画叠加位移。
## 末端骨骼（手、脚）统一压平成与人物同向，手里的鼓槌和脚下的踏板才不会跟着前臂乱转。
const LIMBS := [
	["arm_r", "UpperArmR", "ForeArmR", "HandR", "HandR/Hit", "ElbowPoleR"],
	["arm_l", "UpperArmL", "ForeArmL", "HandL", "HandL/Hit", "ElbowPoleL"],
	["leg_r", "ThighR", "ShinR", "FootR", "FootR/Hit", "KneePoleR"],
	["leg_l", "ThighL", "ShinL", "FootL", "FootL/Hit", "KneePoleL"],
]

## 身体上的叠加层。每根骨骼有两个 Node3D：Idle<骨骼> 由待机律动驱动，Hit<骨骼> 由命中动作驱动，
## StickIK 把两者依次乘到骨骼姿态上。Hips 的位置也叠加。
const LAYER_BONES: Array[String] = ["Hips", "Spine", "Chest", "Head"]
