extends Control
## The left-hand score cover anchors the title and folds into the results display.

const UI := preload("res://scripts/ui/ui_kit.gd")
const DISPLAY := preload("res://assets/fonts/Anton-Regular.ttf")
const TEXT := preload("res://assets/fonts/chinese.tres")

var _heading := "KALIOPE"
var _caption := "一首只有铺底的歌"
var _completion := -1.0
var _entrance := 1.0
var _motion: Tween


func present(heading: String, caption: String, completion: float) -> void:
	_heading = heading
	_caption = caption
	_completion = completion
	if _motion:
		_motion.kill()
	_entrance = 0.0
	_motion = create_tween()
	_motion.tween_property(self, "_entrance", 1.0, 0.54).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 1.0 or h < 1.0:
		return
	var left := w * 0.057
	var edge := w * 0.405
	var pulse := G.beat_pulse
	var top := Vector2(edge * 0.94, 0.0)
	var fold := Vector2(edge * 1.09, h * 0.247)
	var bend := Vector2(edge * 0.86, h * 0.682)
	var foot := Vector2(edge * 0.96, h * 0.827)
	var tail := Vector2(edge * 1.20, h * 0.827)
	var stop := Vector2(edge * 1.03, h)
	var sheet := PackedVector2Array([Vector2.ZERO, top, fold, bend, foot, tail, stop, Vector2(0.0, h)])
	UI.polygon(self, sheet, UI.fade(UI.INK, 0.988))
	draw_polyline(PackedVector2Array([top, fold, bend, foot, tail, stop]), UI.fade(UI.PAPER, 0.45), 1.8, true)
	draw_line(fold, bend, UI.ACID, 2.6, true)
	# The small transport marks read the current beat even on the title screen.
	var clock_mark := Vector2(left, h * 0.181)
	var beat_index := clampi(int(G.beat_phase * 12.0), 0, 11)
	for i in 12:
		var x := clock_mark.x + i * 11.0
		var height := 10.0 + (6.0 if i % 4 == 0 else 0.0) + (pulse * 7.0 if i == beat_index else 0.0)
		draw_line(Vector2(x, clock_mark.y), Vector2(x + 3.0, clock_mark.y - height),
			UI.ACID if i == beat_index else UI.fade(UI.PAPER, 0.31), 1.9, true)
	draw_line(Vector2(left, h * 0.492), Vector2(left + minf(424.0, w * 0.28), h * 0.492),
		UI.fade(UI.PAPER, 0.22), 1.5, true)

	if _completion >= 0.0:
		_draw_results(left, h, edge)
	else:
		var p := Vector2(left - (1.0 - _entrance) * 21.0, h * 0.348)
		var point := int(minf(153.0, w * 0.081))
		UI.text(self, DISPLAY, _heading, p, point, UI.fade(UI.PAPER, _entrance))
		UI.text(self, TEXT, _caption, Vector2(left, h * 0.446), 31, UI.fade(UI.PAPER, _entrance * 0.86))


func _draw_results(left: float, height: float, edge: float) -> void:
	var cy := height * 0.348
	var point := int(minf(182.0, size.x * 0.097))
	var text_right := left + DISPLAY.get_string_size(_heading, HORIZONTAL_ALIGNMENT_LEFT, -1, point).x
	var radius := clampf((edge * 0.91 - text_right - 36.0) * 0.5, 45.0, 118.0)
	var center := Vector2(text_right + radius + 18.0, cy - 3.0)
	# A sweep around open space leaves the score's typography readable at every value.
	var a := -PI * 0.81
	var b := PI * 0.87
	draw_arc(center, radius, a, b, 54, UI.fade(UI.PAPER, 0.15), 2.0, true)
	draw_arc(center, radius, a, a + (b - a) * maxf(0.001, _completion * _entrance),
		54, UI.ACID, 4.0, true)
	for i in 17:
		var ray := Vector2.from_angle(lerpf(a, b, float(i) / 16.0))
		draw_line(center + ray * (radius + 9.0), center + ray * (radius + 16.0 + (6.0 if i % 4 == 0 else 0.0)),
			UI.fade(UI.PAPER, 0.37), 1.5, true)
	UI.text(self, DISPLAY, _heading, Vector2(left, cy), point,
		UI.fade(UI.PAPER, _entrance))
	UI.text(self, TEXT, _caption, Vector2(left, height * 0.446), 29, UI.fade(UI.PAPER, _entrance))
