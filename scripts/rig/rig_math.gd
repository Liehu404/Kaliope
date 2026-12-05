class_name RigMath
extends RefCounted
## 骨骼解算用的小工具。


## 双骨 IK：从 root 到 target，两段骨长 a、b。pole 指示中间关节（肘、膝）朝向。
## 返回 [中间关节位置, 末端位置]，目标超出臂展时末端落在可达的最远处。
static func two_bone(root: Vector3, target: Vector3, a: float, b: float, pole: Vector3) -> Array:
	var to := target - root
	var d := clampf(to.length(), absf(a - b) + 0.002, a + b - 0.002)
	var u := to.normalized() if to.length() > 0.0001 else Vector3.DOWN
	var cos_a := (a * a + d * d - b * b) / (2.0 * a * d)
	var ang := acos(clampf(cos_a, -1.0, 1.0))
	var perp := pole - u * pole.dot(u)
	if perp.length() < 0.001:
		perp = u.cross(Vector3.RIGHT)
	perp = perp.normalized()
	var mid := root + (u * cos(ang) + perp * sin(ang)) * a
	return [mid, root + u * d]


## 把 -Y 方向转到 dir 的最短旋转。骨骼静止时都朝 -Y，所以它就是骨骼的局部旋转。
static func aim_down(dir: Vector3) -> Quaternion:
	var d := dir.normalized()
	if d.dot(Vector3.DOWN) < -0.9999:
		return Quaternion(Vector3.RIGHT, PI)
	return Quaternion(Vector3.DOWN, d)


static func euler_q(deg: Vector3) -> Quaternion:
	return Quaternion.from_euler(deg * (PI / 180.0))
