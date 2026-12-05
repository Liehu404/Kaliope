@tool
class_name Hud
extends Control

const INK := Color("101717")
const PAPER := Color("E6EFEC")
const MUTED := Color("9DAFAC")
const GOLD := Color("E9CC91")
const PAST := 1.15
const AHEAD := 5.85
const PREVIEW_SCORE := preload("res://data/live_score.json")
const BUILTIN_SONG := preload("res://data/song.json")
const CHINESE_FONT := preload("res://assets/fonts/chinese.tres")
const NUMBER_FONT := preload("res://assets/fonts/Anton-Regular.ttf")

@export_group("Score Layout")
@export var track_top := 113.0
@export var track_bottom := 107.0
@export var label_width := 205.0
@export var right_margin := 28.0
@export var lane_inset := 15.0

@onready var score_panel: ColorRect = $ScorePanel
@onready var section_card: ColorRect = $SectionCard
@onready var prompt_card: ColorRect = $PromptCard
@onready var _prompt_width := prompt_card.size.x

var tracks: Array
var played: Array[Dictionary]
var colors: Array[Color] = []
var starts := PackedInt32Array()
var bed: Array
var section_name := ""
var beat := -4.0
var bar := 1
var hits := 0
var guide_lane := -1
var guide_beat := INF
var held_lanes := {}
var _energy := PackedFloat32Array()
var _landed := PackedByteArray()
var _pads := {}
var _traces: Array[PackedVector2Array] = []
var _trace_beat := -INF

func setup(rows: Array, marks: Array[Dictionary], peaks: Array) -> void:
	tracks = rows
	played = marks
	bed = peaks
	starts.resize(rows.size())
	_energy.resize(rows.size())
	_landed.resize(rows.size())
	for track: Dictionary in tracks:
		colors.append(Color(track.color).lerp(Color("C9D8D2"), 0.46))
		_traces.append(PackedVector2Array())

func _ready() -> void:
	if Engine.is_editor_hint():
		var preview_marks: Array[Dictionary] = []
		for track in PREVIEW_SCORE.data.tracks:
			preview_marks.append({})
		setup(PREVIEW_SCORE.data.tracks, preview_marks, PREVIEW_SCORE.data.bed)
		section_name = "前奏"
		guide_lane = 0
		guide_beat = 0.0

func strike(lane: int, landed: bool) -> void:
	_energy[lane] = 1.0
	_landed[lane] = int(landed)

func select_pad(device: int, lane: int) -> void:
	if lane<0:
		_pads.erase(device)
	else:
		_pads[device] = lane

func _process(dt: float) -> void:
	if Engine.is_editor_hint():
		queue_redraw()
		return
	prompt_card.size.x = minf(_prompt_width, panel_rect().position.x - 2 * prompt_card.position.x)
	for i in _energy.size():
		_energy[i] = move_toward(_energy[i],0,dt*2.5)
	if beat-_trace_beat>=.06:
		_trace_beat = beat
		for i in _traces.size():
			var trace := _traces[i]
			while not trace.is_empty() and trace[0].x<beat-PAST:
				trace.remove_at(0)
			var amplitude := maxf(_energy[i],.47 if held_lanes.has(i) else 0)
			trace.append(Vector2(beat,amplitude))
			_traces[i] = trace
	queue_redraw()

func panel_rect() -> Rect2:
	return score_panel.get_rect()

func _row_height() -> float:
	return (panel_rect().size.y - track_top - track_bottom) / maxi(1, tracks.size())

func row_rect(index: int) -> Rect2:
	var box := panel_rect()
	var h := _row_height()
	return Rect2(box.position.x + lane_inset, box.position.y + track_top + index * h, box.size.x - 2 * lane_inset, h)

func on_score(pos: Vector2) -> bool:
	return panel_rect().has_point(pos)

func lane_at(pos: Vector2) -> int:
	for i in tracks.size():
		if row_rect(i).has_point(pos):
			return i
	return -1

func _text(msg: String, pos: Vector2, px: int, col: Color, family := "cn") -> void:
	var font: Font = NUMBER_FONT if family == "num" else CHINESE_FONT
	if not Engine.is_editor_hint():
		font = G.font(family)
	draw_string(font, pos, msg, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)

func _diamond(pos: Vector2, r: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([pos+Vector2(0,-r),pos+Vector2(r,0),pos+Vector2(0,r),pos+Vector2(-r,0)]),color)

func _x(at: float, left: float, right: float) -> float:
	return left+(at-beat+PAST)*(right-left)/(AHEAD+PAST)

func _draw() -> void:
	if tracks.is_empty():
		return
	var box := panel_rect()
	var left := box.position.x + label_width
	var right := box.end.x - right_margin
	var mark := _x(beat,left,right)
	var top := row_rect(0).position.y
	var bottom := row_rect(tracks.size()-1).end.y
	for i in tracks.size():
		var row := row_rect(i)
		var col := colors[i]
		var energy := _energy[i]
		var hover := row.has_point(get_local_mouse_position())
		var base := Color("192323") if i%2==0 else Color("141E1F")
		if hover or held_lanes.has(i):
			base = base.lightened(.075)
		draw_rect(Rect2(row.position,row.size-Vector2(0,2)),base.lerp(col,.17*energy))
		var cy := row.get_center().y
		draw_rect(Rect2(row.position.x+2,cy-14,4,28),col)
		var key_box := Rect2(row.position.x+16,cy-15,31,30)
		draw_rect(key_box,col if held_lanes.has(i) else Color("2C3939"))
		_text(str((i+1)%10),key_box.position+Vector2(10,23),21,INK if held_lanes.has(i) else PAPER,"num")
		_text(tracks[i].label,Vector2(key_box.end.x+13,cy+11),30,col)
		for device in _pads:
			if _pads[device]==i:
				_text("P%d" % (int(device)+1),Vector2(left-40,cy+8),18,GOLD,"num")
				break
	for tick in range(ceili(beat-PAST),floori(beat+AHEAD)+1):
		var tx := _x(tick,left,right)
		var major := posmod(tick,4)==0
		draw_line(Vector2(tx,top-5),Vector2(tx,bottom),Color("576865") if major else Color("2F3D3D"),2 if major else 1)
		if tick>=0 and major:
			_text("%02d" % (floori(tick/4.0)+1),Vector2(tx+4,top-13),23,MUTED,"num")
	var bed_y := bottom+42
	_text("伴奏",Vector2(box.position.x+77,bed_y+8),25,MUTED)
	var lead := float(BUILTIN_SONG.data.lead_beats) if Engine.is_editor_hint() else Clock.lead
	for j in range(ceili((beat-PAST+lead)*4),floori((beat+AHEAD+lead)*4)+1):
		if j<0 or j>=bed.size():
			continue
		var xx := _x(j*.25-lead,left,right)
		var amp := maxf(1.5,float(bed[j])*16)
		draw_line(Vector2(xx,bed_y-amp),Vector2(xx,bed_y+amp),Color("82B7AD"),4,true)
	draw_line(Vector2(mark,top-12),Vector2(mark,bed_y+21),GOLD,2,true)
	_diamond(Vector2(mark,top-13),6,GOLD)
	for i in tracks.size():
		_draw_notes(i,left,right,mark)
	draw_line(Vector2(box.position.x+22,bottom+72),Vector2(right,bottom+72),Color("354444"),1)
	_text("合拍  %d" % hits,Vector2(right-154,box.end.y-11),23,PAPER)
	_draw_stage_info()

func _draw_notes(lane: int, left: float, right: float, mark: float) -> void:
	var row := row_rect(lane)
	var cy := row.get_center().y
	var col := colors[lane]
	var events: Array = tracks[lane].events
	# Include long notes whose end is still visible after the attack window.
	var next := starts[lane]
	if next<events.size() and float(events[next].beat)>beat+AHEAD+1.0:
		var next_bar := floori(float(events[next].beat)/4.0)+1
		_text("%02d 小节进" % next_bar,Vector2(right-100,cy+7),20,Color("96A8A6"))
	var index := maxi(0,starts[lane]-1)
	while index>0 and float(events[index-1].beat)+float(events[index-1].length)>=beat-PAST:
		index -= 1
	while index<events.size():
		var event: Dictionary = events[index]
		var at := float(event.beat)
		if at>beat+AHEAD:
			break
		var head := _x(at,left,right)
		var tail := minf(right,_x(at+float(event.length),left,right))
		if tail>=left and head<=right:
			var struck := played[lane].has(index)
			var tint := col if at>=beat-.07 or struck else col.darkened(.48)
			var h := 10.0 if float(event.length)<.7 else 14.0
			var start := maxf(left,head)
			var length := maxf(2, tail - start)
			draw_rect(Rect2(start, cy - h * 0.5, length, h), Color(tint, 0.24))
			draw_line(Vector2(start, cy), Vector2(tail, cy), tint, 1.5, true)
			# Preserve the attack at its actual beat as the phrase scrolls past.
			for pulse in range(ceili((start - head) / 7.0), floori((tail - head) / 7.0) + 1):
				var x := head + pulse * 7.0
				var progress := (x - head) / maxf(1.0, _x(at + float(event.length), left, right) - head)
				var amplitude := (1.0 - progress) * h * (0.22 + 0.61 * absf(sin(pulse * 1.17 + lane)))
				draw_line(Vector2(x, cy - amplitude), Vector2(x, cy + amplitude), tint, 2.0)
			if head>=left:
				if event.get("guide",false):
					_diamond(Vector2(head,cy),12,GOLD if not struck else PAPER)
					_diamond(Vector2(head,cy),5,INK)
				else:
					draw_rect(Rect2(head-2,cy-10,4,20),tint)
				if lane==guide_lane and is_equal_approx(at,guide_beat):
					draw_arc(Vector2(head,cy),19,0,TAU,28,GOLD,2,true)
		index += 1
	var trail := PackedVector2Array()
	for sample: Vector2 in _traces[lane]:
		if sample.y>.01:
			var sx := _x(sample.x,left,right)
			var shape := sin(sample.x*TAU*4.6+lane)*sample.y
			trail.append(Vector2(sx,cy+shape*row.size.y*.21))
		elif trail.size()>0:
			if trail.size()>1:
				draw_polyline(trail,col,2.5,true)
			trail.clear()
	if trail.size()>1:
		draw_polyline(trail,col,2.5,true)
	if _energy[lane]>.02:
		var energy := _energy[lane]
		draw_arc(Vector2(mark,cy),12+(1-energy)*18,0,TAU,32,Color(col,energy),3,true)
		draw_circle(Vector2(mark,cy),5+energy*4,PAPER if _landed[lane] else col,true,-1,true)

func _draw_stage_info() -> void:
	var section_origin := section_card.position
	var bars := int(BUILTIN_SONG.data.bars) if Engine.is_editor_hint() else int(Clock.song.bars)
	_text(section_name, section_origin + Vector2(16, 41), 37, PAPER)
	_text("%02d  /  %d" % [bar, bars], section_origin + Vector2(18, 75), 25, GOLD, "num")
	var prompt_origin := prompt_card.position
	var beat_duration := 60.0 / float(BUILTIN_SONG.data.bpm) if Engine.is_editor_hint() else Clock.beat_len
	var ready := absf(guide_beat - beat) * beat_duration <= .24
	draw_rect(Rect2(prompt_origin, Vector2(5, prompt_card.size.y)), GOLD if ready else MUTED)
	draw_rect(Rect2(prompt_origin + Vector2(18, 23), Vector2(83, 46)), GOLD if ready else Color("344440"))
	_text("空格", prompt_origin + Vector2(31, 56), 29, INK if ready else PAPER)
	var message := "尾奏" if guide_lane < 0 else str(tracks[guide_lane].label)
	_text(message, prompt_origin + Vector2(117, 53), 39, PAPER)
	_text("现在按" if ready else "跟主拍", prompt_origin + Vector2(121, 80), 20, GOLD)
