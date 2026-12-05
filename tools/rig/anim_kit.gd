extends RefCounted
## 关键帧工具。位置轨用 Vector3，旋转轨用欧拉角（度），全部使用三次插值。

static func make(length: float, loop := false) -> Animation:
	var a := Animation.new()
	a.length = length
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	return a


static func pos(a: Animation, path: String, keys: Array) -> void:
	var t := a.add_track(Animation.TYPE_POSITION_3D)
	a.track_set_path(t, NodePath(path))
	a.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC)
	for k: Array in keys:
		a.position_track_insert_key(t, k[0], k[1])


static func rot(a: Animation, path: String, keys: Array) -> void:
	var t := a.add_track(Animation.TYPE_ROTATION_3D)
	a.track_set_path(t, NodePath(path))
	a.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC)
	for k: Array in keys:
		a.rotation_track_insert_key(t, k[0], Quaternion.from_euler((k[1] as Vector3) * (PI / 180.0)))


## 把关于拍数的周期函数烘焙成循环关键帧，每拍 per_beat 个采样。
## 动画总长必须是整数拍，函数的周期必须能整除总拍数，否则循环接缝处会跳变。
static func bake_pos(a: Animation, path: String, beat_sec: float, fn: Callable, per_beat := 8) -> void:
	var n := roundi(a.length / beat_sec * per_beat)
	var keys := []
	for i in n + 1:
		keys.append([float(i) / per_beat * beat_sec, fn.call(float(i % n) / per_beat)])
	pos(a, path, keys)


static func bake_rot(a: Animation, path: String, beat_sec: float, fn: Callable, per_beat := 8) -> void:
	var n := roundi(a.length / beat_sec * per_beat)
	var keys := []
	for i in n + 1:
		keys.append([float(i) / per_beat * beat_sec, fn.call(float(i % n) / per_beat)])
	rot(a, path, keys)


## 以整数拍为中心的脉冲，1 在拍上，两侧按高斯衰减，周期为 4 拍。
static func pulse(b: float, at: float, width := 0.14) -> float:
	var d := fposmod(b - at + 2.0, 4.0) - 2.0
	return exp(-(d * d) / (2.0 * width * width))


## 每拍一次的下沉，拍上为 1，半拍处为 0。
static func dip(b: float) -> float:
	return pow(0.5 + 0.5 * cos(TAU * b), 2.0)


static func wave(b: float, period: float, phase := 0.0) -> float:
	return sin(TAU * b / period + phase)
