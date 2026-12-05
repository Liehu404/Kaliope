@tool
class_name FrogWrist
extends Marker3D
## 可以在各席位的 Play 动画里逐帧编辑手腕姿态和四根手指的收放。
## 手掌在乐器坐标中的基础姿势。动画旋转轨在其上叠加击奏。
@export var grip_degrees := Vector3.ZERO
@export_range(0, 1) var thumb := 0.0
@export_range(0, 1) var index := 0.0
@export_range(0, 1) var middle := 0.0
@export_range(0, 1) var outer := 0.0
