extends RefCounted
## 四位乐手的站位、乐器位置和关节控制器的静止位置。构建场景和关键帧时共用。
## 坐标是人物空间：原点在脚下，+Y 向上，人物朝 +Z。人物的右手在 -X。

const STANDING_HIPS := 0.80
const SEATED_HIPS := 0.55
## 吉他和贝斯的整体抬高并向身体靠拢，拨弦手伸直时也够得到琴弦（手臂总长 0.64 米）。
const GEAR_LIFT := Vector3(0.0, 0.15, -0.10)


static func hips_y(role: String) -> float:
	return SEATED_HIPS if role == "drummer" else STANDING_HIPS


## 脊柱骨骼的静止位置。乐器位置以它为原点书写，改站姿时乐器跟着移动。
static func spine(role: String) -> Vector3:
	return Vector3(0, hips_y(role) + 0.10, 0)


## 乐器琴身中心（人物空间）和琴颈起止点。吉他和贝斯挂在脊柱上，随躯干摆动。
static func body_center(role: String) -> Vector3:
	return spine(role) + (Vector3(0.02, -0.20, 0.26) if role == "guitar" else Vector3(0.0, -0.22, 0.26)) + GEAR_LIFT


static func neck(role: String) -> Array:
	var s := spine(role)
	if role == "bass":
		return [s + Vector3(0.14, -0.17, 0.26) + GEAR_LIFT, s + Vector3(0.95, 0.10, 0.27) + GEAR_LIFT]
	return [s + Vector3(0.17, -0.15, 0.26) + GEAR_LIFT, s + Vector3(0.80, 0.12, 0.27) + GEAR_LIFT]


## 琴颈方向（从琴身指向琴头的单位向量）。
static func neck_dir(role: String) -> Vector3:
	var n := neck(role)
	return ((n[1] as Vector3) - (n[0] as Vector3)).normalized()


## 指板上 u（0 到 1）处的点。
static func neck_at(role: String, u: float) -> Vector3:
	var n := neck(role)
	return (n[0] as Vector3).lerp(n[1], u)


## 鼓件中心。右手打 snare、tom1、floor、crash，左手打 snare、tom2、hat。
const PADS := {
	"snare": Vector3(0.0, 0.70, 0.50),
	"tom1": Vector3(-0.24, 0.86, 0.60),
	"tom2": Vector3(0.22, 0.86, 0.60),
	"floor": Vector3(-0.62, 0.66, 0.38),
	"hat": Vector3(0.46, 0.80, 0.40),
	"crash": Vector3(-0.50, 1.14, 0.30),
}
## 鼓槌尖相对手腕的位置（人物空间，手已压平，所以不随前臂转动）。手腕停在鼓面上方 -STICK_TIP 处，槌尖刚好触面。
const STICK_TIP := Vector3(0.0, -0.14, 0.26)
const STICK_STANDOFF := Vector3(0.0, 0.14, -0.26)
const KICK := Vector3(0.0, 0.31, 0.80)


static func pad_top(pad: String) -> Vector3:
	return (PADS[pad] as Vector3) + STICK_STANDOFF


## 左右手、左右脚的静止位置，顺序是 [HandR, HandL, FootR, FootL]。
static func rest(role: String) -> Array:
	var s := spine(role)
	match role:
		"guitar":
			return [s + Vector3(-0.02, -0.20, 0.31) + GEAR_LIFT, neck_at(role, 0.55) + Vector3(0, 0, -0.035),
				Vector3(-0.30, 0.045, 0.05), Vector3(0.28, 0.045, -0.08)]
		"bass":
			return [s + Vector3(-0.02, -0.22, 0.31) + GEAR_LIFT, neck_at(role, 0.40) + Vector3(0, 0, -0.035),
				Vector3(-0.27, 0.045, 0.04), Vector3(0.27, 0.045, -0.07)]
		"keys":
			return [Vector3(-0.20, 1.01, 0.36), Vector3(0.20, 1.01, 0.36),
				Vector3(-0.20, 0.045, 0.02), Vector3(0.20, 0.045, 0.0)]
		_:
			return [Vector3(-0.16, 0.90, 0.30), Vector3(0.18, 0.90, 0.30),
				Vector3(-0.10, 0.10, 0.60), Vector3(0.28, 0.06, 0.30)]


## 肘和膝的极向点。
static func poles(role: String) -> Dictionary:
	var s := spine(role)
	var hy := hips_y(role)
	var knee_z := 1.0 if role != "drummer" else 1.4
	return {
		"ElbowPoleR": s + Vector3(-0.9, -0.25, -0.15), "ElbowPoleL": s + Vector3(0.9, -0.25, -0.15),
		"KneePoleR": Vector3(-0.35, hy * 0.8, knee_z), "KneePoleL": Vector3(0.35, hy * 0.8, knee_z),
	}


static func anchor(role: String) -> String:
	return "Spine" if role in ["guitar", "bass"] else ""


## 乐器上的演奏点（人物空间）。光圈落点、火花和地面涟漪都从这里出发。
static func marker(role: String) -> Vector3:
	match role:
		"keys":
			return Vector3(0.0, 1.00, 0.42)
		"drummer":
			return Vector3(0.0, 1.00, 0.50)
		_:
			return Vector3(0.05, 1.00, 0.38)
