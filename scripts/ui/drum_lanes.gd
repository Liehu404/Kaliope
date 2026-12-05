extends Control
## A linked ribbon marks the open gesture window; its four keys have no individual deadlines.
signal pad_pressed(index: int)
const Kit := preload("res://scripts/ui/ui_kit.gd")
var cue: Dictionary
var notes: Array[Dictionary]
var beat := 0.0
var progress := 0
var armed := false
var hits: Dictionary
var silent_at := 0.0

func setup(chart: Dictionary, warmup: Array[Dictionary]) -> void:
	cue = chart
	notes = warmup

func display(at: float, prefix: int, ready: bool, played: Dictionary, tail: float) -> void:
	beat = at
	progress = prefix
	armed = ready
	hits = played
	silent_at = tail
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var index := clampi(floori(event.position.x * 4 / size.x), 0, 3)
		pad_pressed.emit(index)
		accept_event()

func _draw() -> void:
	if cue.is_empty():
		return
	var cell := size.x / 4.0
	var line := size.y - 54.0
	var font := get_theme_default_font()
	var scale_y := maxf(1.0, (line - 10.0) / 3.0)
	var keys: Array = cue.gesture.keyboard
	for i in keys.size():
		var x := cell * i
		var color := G.GOLD if i < progress else G.GRAY
		Kit.box(self, Rect2(x + 3, 0, cell - 6, size.y), Color(0.14, 0.12, 0.23, 0.91), 12)
		Kit.text(self, font, keys[i], Vector2(x + cell / 2, size.y - 27), 30, color, 1)
	var cutoff := float(cue.start_beat) - float(cue.audio_lead_beats)
	var top := clampf(line - (cutoff - beat) * scale_y, 0, line)
	var bottom := clampf(line - (float(cue.prepare_beat) - beat) * scale_y, 0, line)
	if bottom > top:
		draw_rect(Rect2(3, top, size.x - 6, bottom - top), Color(0.99, 0.76, 0.38, 0.18))
		draw_line(Vector2(3, bottom), Vector2(size.x - 3, bottom), G.GOLD, 4)
		for i in keys.size():
			Kit.disc(self, Vector2((i + 0.5) * cell, maxf(top, bottom - 8)), 7, G.GOLD if i < progress else G.PAPER)
	draw_line(Vector2(3, line), Vector2(size.x - 3, line), G.PAPER, 2)
	for i in notes.size():
		var y := line - (float(notes[i].beat) - beat) * scale_y
		if y < 6 or y > line + 10 or hits.has(i):
			continue
		var lane := keys.find(notes[i].pad)
		Kit.box(self, Rect2(cell * lane + 10, y - 6, cell - 20, 12), G.PLAYER_COLORS[lane], 6)
	var onset := float(cue.start_beat) + float(cue.control.open_at)
	if armed and beat >= onset and beat < silent_at:
		var remaining := (silent_at - beat) / (float(cue.control.default_silent_at) - float(cue.control.open_at))
		Kit.box(self, Rect2(3, line - 9, (size.x - 6) * clampf(remaining, 0, 1), 9), G.GOLD, 4)
