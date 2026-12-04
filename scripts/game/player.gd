class_name Player
extends RefCounted
## 一位玩家。没有 UWB 握把，所以握把统一成一份状态：位置、速度、扳机、按钮、倾斜。
## 鼠标、键盘、机器人替身都往这份状态里写，乐器只读它。

signal swing(strength: float)       # 挥击：鼠标左键、空格
signal trig_changed(down: bool)     # 扳机：按住（划弦、拉弓、吹奏）
signal btn_changed(down: bool)      # 握把按钮：右键、Shift
signal swing_l(strength: float)     # 左手挥击：空格、F

var id := 0
var kind := "mouse"                 # mouse | kb | bot
var color := Color.WHITE
var shape := "circle"
var label := ""
var skill := 0.8                    # 机器人：0 手忙脚乱 … 1 很稳
var pos := Vector3.ZERO             # z=0 平面的世界坐标，未平滑
var vel := Vector2.ZERO             # 世界速度 m/s，已平滑
var trig := false
var btn := false
var tilt := 0.0                     # -1..1
var active := true                  # 光标在自己的激活区内
var panel: Node3D                   # 所属 Panel，舞台、地图视图时为 null 也可
var slots: Array[String] = []       # 当前分配的槽位
var hist: Array = []                # [bar, 命中质量 0..1]
var stats := {"streak": 0, "best_streak": 0, "max_power": 0.0, "hits": 0, "perfect": 0,
		"solos": 0, "insts": [], "sync_best": 0.0}
var has_two := true                 # 两只握把。鼠标玩家的左手是右手镜像，空格 / F 是左手挥击
var pos_l := Vector3.ZERO           # 左手位置（鼠标玩家：右手关于身体中心的镜像）
var calib := {"center": Vector2.ZERO, "reach": 1.0, "lift": 1.7, "mouth": Vector2(0, 1.35), "done": false}
var led := Color.WHITE              # 虚拟握把：灯带当前颜色
var led_pulse := 0.0                # 命中亮度
var motor := 0.0                    # 马达震动强度
var swing_l_t := -9.0               # 左手最近一次挥击的歌曲时间
var swing_r_t := -9.0

var _prev := Vector3.ZERO


func move_to(p: Vector3, dt: float) -> void:
	if dt > 0.0:
		var v := Vector2(p.x - _prev.x, p.y - _prev.y) / dt
		vel = vel.lerp(v, clampf(dt * 18.0, 0.0, 1.0))
	pos = p
	_prev = p


func fire_swing(strength: float = 0.6) -> void:
	stats["max_power"] = maxf(stats["max_power"], strength)
	swing_r_t = Clock.now()
	swing.emit(strength)


func fire_swing_l(strength: float = 0.6) -> void:
	swing_l_t = Clock.now()
	swing_l.emit(strength)


## 握把：命中亮一下，震一下。
func grip_hit(strength: float = 1.0, c: Color = Color.WHITE) -> void:
	led_pulse = maxf(led_pulse, strength)
	motor = maxf(motor, strength * 0.8)
	led = c


func set_trig(v: bool) -> void:
	if trig != v:
		trig = v
		trig_changed.emit(v)


func set_btn(v: bool) -> void:
	if btn != v:
		btn = v
		btn_changed.emit(v)


## 记录一次命中质量，供指挥分配和全队准确度使用。
func record(bar: int, q: float) -> void:
	hist.append([bar, q])
	if hist.size() > 64:
		hist.pop_front()
	if q > 0.0:
		stats["hits"] += 1
	if q >= 0.95:
		stats["perfect"] += 1
	if q >= 0.8:
		stats["streak"] += 1
		stats["best_streak"] = maxi(stats["best_streak"], stats["streak"])
	else:
		stats["streak"] = 0


func recent_quality(bar: int, bars: int = 8) -> float:
	var s := 0.0
	var n := 0
	for h in hist:
		if h[0] > bar - bars:
			n += 1
			if h[1] >= 0.6:
				s += 1.0
	return s / n if n >= 3 else -1.0


func is_human() -> bool:
	return kind != "bot"
