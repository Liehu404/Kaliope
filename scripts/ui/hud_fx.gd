@tool
class_name HudFx
extends RefCounted
## 命中特效：判定键外扩的光环、轨道色火花和 PERFECT / GOOD / MISS 浮字。
## 全是短命的手绘图形，不创建节点，绘制交给 Hud 的 _draw。

const UI := preload("res://scripts/ui/ui_kit.gd")
const MAX_SPARKS := 140

var _rings: Array = []
var _sparks: Array = []
var _pops: Array = []
var _rng := RandomNumberGenerator.new()


func clear() -> void:
	_rings.clear()
	_sparks.clear()
	_pops.clear()


## 命中光环和火花。strong 表示命中了谱面上的音符，自由弹奏只给一圈轻的。
func burst(at: Vector2, col: Color, radius: float, strong: bool) -> void:
	_rings.append({"at": at, "col": col, "r": radius, "age": 0.0, "life": 0.36 if strong else 0.23})
	for k in 7 if strong else 2:
		var a := _rng.randf() * TAU
		var dir := Vector2(cos(a), sin(a))
		var speed := _rng.randf_range(62.0, 184.0 if strong else 93.0)
		_sparks.append({"at": at + dir * radius, "v": dir * speed + Vector2(0.0, -50.0), "col": col,
			"r": _rng.randf_range(1.8, 2.8), "age": 0.0, "life": _rng.randf_range(0.24, 0.53)})
	if _sparks.size() > MAX_SPARKS:
		_sparks = _sparks.slice(_sparks.size() - MAX_SPARKS)


## 浮字。align 0 表示 at 是文字左端，1 居中。
func pop(at: Vector2, text: String, col: Color, size := 26, align := 0) -> void:
	_pops.append({"at": at, "text": text, "col": col, "size": size, "align": align, "age": 0.0, "life": 0.78})
	if _pops.size() > 12:
		_pops.pop_front()


func update(dt: float) -> void:
	for group: Array in [_rings, _sparks, _pops]:
		var i := group.size() - 1
		while i >= 0:
			var e: Dictionary = group[i]
			e.age += dt
			if e.age >= e.life:
				group.remove_at(i)
			elif e.has("v"):
				e.v = (e.v as Vector2) * exp(-dt * 3.2) + Vector2(0.0, 150.0) * dt
				e.at += e.v * dt
			i -= 1


func is_idle() -> bool:
	return _rings.is_empty() and _sparks.is_empty() and _pops.is_empty()


func draw(ci: CanvasItem, num_font: Font) -> void:
	for e: Dictionary in _rings:
		var u: float = e.age / e.life
		var fall := 1.0 - u
		var radius: float = e.r * (1.0 + 0.60 * (1.0 - fall * fall))
		var c: Color = e.col
		var offset := Vector2(radius, radius * 0.67)
		var center: Vector2 = e.at
		UI.tag(ci, Rect2(center - offset, offset * 2.0), Color.TRANSPARENT, radius * 0.38,
			UI.fade(c, fall * 0.72), 1.4 + fall * 0.8)
	for e: Dictionary in _sparks:
		var u: float = e.age / e.life
		var length: float = e.r * (1.0 - 0.6 * u)
		var at: Vector2 = e.at
		ci.draw_line(at, at + Vector2(length * 2.6, -length), UI.fade(e.col, 1.0 - u), 1.6, true)
	for e: Dictionary in _pops:
		var u: float = e.age / e.life
		var rise := 1.0 - pow(1.0 - minf(u * 1.6, 1.0), 3.0)
		var bounce := 1.0 + 0.30 * maxf(0.0, 1.0 - u * 7.0)
		var a := 1.0 - smoothstep(0.45, 1.0, u)
		var at: Vector2 = e.at + Vector2(0.0, -18.0 * rise)
		var s := int(e.size * bounce)
		# 先画一层深色外晕，浮字在亮背景上也读得清。
		UI.text(ci, num_font, e.text, at + Vector2(0, 2), s, UI.fade(UI.INK, 0.78 * a), e.align)
		UI.text(ci, num_font, e.text, at, s, UI.fade(e.col, a), e.align)
