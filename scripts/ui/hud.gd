class_name Hud
extends Control

const INK := Color("171423")
const PANEL := Color(.063,.055,.095,.97)
const PAPER := Color("F6EDDD")
const MUTED := Color("ABA5B6")
const GOLD := Color("FFDD74")
const PAST := 1.15
const AHEAD := 5.85

var tracks: Array
var played: Array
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
var judge_text := ""
var judge_color := Color.WHITE
var _energy := PackedFloat32Array()
var _landed := PackedByteArray()
var _pads := {}
var _traces: Array[PackedVector2Array] = []
var _trace_beat := -INF

func setup(rows: Array, marks: Array, peaks: Array) -> void:
	tracks = rows
	played = marks
	bed = peaks
	starts.resize(rows.size())
	_energy.resize(rows.size())
	_landed.resize(rows.size())
	colors.clear()
	_traces.clear()
	for track: Dictionary in tracks:
		colors.append(Color(track.color))
		_traces.append(PackedVector2Array())

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## 判定提示：PERFECT / GOOD / LATE / MISS
func set_judge(text: String, color: Color) -> void:
	judge_text = text
	judge_color = color


func strike(lane: int, landed: bool) -> void:
	if lane < 0 or lane >= _energy.size():
		return
	_energy[lane] = 1.0
	_landed[lane] = int(landed)

func select_pad(device: int, lane: int) -> void:
	if lane<0:
		_pads.erase(device)
	else:
		_pads[device] = lane

func _process(dt: float) -> void:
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
	var w := maxf(1040, size.x*.55)
	return Rect2(size.x-w-38,50,w,size.y-100)

func _row_height() -> float:
	return (panel_rect().size.y-220)/maxi(1,tracks.size())

func row_rect(index: int) -> Rect2:
	var box := panel_rect()
	var h := _row_height()
	return Rect2(box.position.x+15,box.position.y+113+index*h,box.size.x-30,h)

func on_score(pos: Vector2) -> bool:
	return panel_rect().has_point(pos)

func lane_at(pos: Vector2) -> int:
	for i in tracks.size():
		if row_rect(i).has_point(pos):
			return i
	return -1

func _text(msg: String, pos: Vector2, px: int, col: Color, family := "cn") -> void:
	draw_string(G.font(family),pos,msg,HORIZONTAL_ALIGNMENT_LEFT,-1,px,col)

func _diamond(pos: Vector2, r: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([pos+Vector2(0,-r),pos+Vector2(r,0),pos+Vector2(0,r),pos+Vector2(-r,0)]),color)

func _x(at: float, left: float, right: float) -> float:
	return left+(at-beat+PAST)*(right-left)/(AHEAD+PAST)

func _draw() -> void:
	if tracks.is_empty():
		return
	var box := panel_rect()
	var left := box.position.x+205
	var right := box.end.x-28
	var mark := _x(beat,left,right)
	draw_rect(Rect2(box.position+Vector2(9,10),box.size),Color(.025,.02,.04,.50))
	draw_rect(box,PANEL)
	draw_rect(Rect2(box.position,Vector2(box.size.x,3)),GOLD)
	_text("现场总谱",box.position+Vector2(26,54),43,PAPER)
	_text("点轨即奏   /   数字键 1–0",Vector2(right-271,box.position.y+48),25,MUTED)
	var top := row_rect(0).position.y
	var bottom := row_rect(tracks.size()-1).end.y
	for i in tracks.size():
		var row := row_rect(i)
		var col := colors[i]
		var energy := _energy[i]
		var hover := row.has_point(get_local_mouse_position())
		var base := Color("282333") if i%2==0 else Color("211D2D")
		if hover or held_lanes.has(i):
			base = base.lightened(.075)
		draw_rect(Rect2(row.position,row.size-Vector2(0,2)),base.lerp(col,.17*energy))
		var cy := row.get_center().y
		draw_rect(Rect2(row.position.x+2,cy-14,4,28),col)
		var key_box := Rect2(row.position.x+16,cy-15,31,30)
		draw_rect(key_box,col if held_lanes.has(i) else Color("393445"))
		_text(str((i+1)%10),key_box.position+Vector2(10,23),21,INK if held_lanes.has(i) else PAPER,"num")
		_text(tracks[i].label,Vector2(key_box.end.x+13,cy+11),30,col)
		for device in _pads:
			if _pads[device]==i:
				_text("P%d" % (int(device)+1),Vector2(left-40,cy+8),18,GOLD,"num")
				break
	for tick in range(ceili(beat-PAST),floori(beat+AHEAD)+1):
		var tx := _x(tick,left,right)
		var major := posmod(tick,4)==0
		draw_line(Vector2(tx,top-5),Vector2(tx,bottom),Color("686172") if major else Color("433C50"),2 if major else 1)
		if tick>=0 and major:
			_text("%02d" % (floori(tick/4.0)+1),Vector2(tx+4,top-13),23,MUTED,"num")
	var bed_y := bottom+42
	_text("伴奏",Vector2(box.position.x+77,bed_y+8),25,MUTED)
	for j in range(ceili((beat-PAST+Clock.lead)*4),floori((beat+AHEAD+Clock.lead)*4)+1):
		if j<0 or j>=bed.size():
			continue
		var xx := _x(j*.25-Clock.lead,left,right)
		var amp := maxf(1.5,float(bed[j])*16)
		draw_line(Vector2(xx,bed_y-amp),Vector2(xx,bed_y+amp),Color("A5A2AD"),4,true)
	draw_line(Vector2(mark,top-12),Vector2(mark,bed_y+21),GOLD,2,true)
	_diamond(Vector2(mark,top-13),6,GOLD)
	for i in tracks.size():
		_draw_notes(i,left,right,mark)
	draw_line(Vector2(box.position.x+22,bottom+72),Vector2(right,bottom+72),Color("453F50"),1)
	_text("◆  主拍",Vector2(box.position.x+27,box.end.y-11),21,GOLD)
	_text("合拍  %d" % hits,Vector2(right-154,box.end.y-11),23,PAPER)
	_draw_stage_info(box.position.x)
	# 判定文字：画在总谱面板顶部中间，字号大、颜色区分完美/失误
	if judge_text != "":
		var right2 := box.end.x-28
		var tw := G.font("num").get_string_size(judge_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 56).x
		_text(judge_text, Vector2(right2 - tw - 24, box.position.y + 56), 56, judge_color, "num")

func _draw_notes(lane: int, left: float, right: float, mark: float) -> void:
	var row := row_rect(lane)
	var cy := row.get_center().y
	var col := colors[lane]
	var events: Array = tracks[lane].events
	# Include long notes whose end is still visible after the attack window.
	var next := starts[lane]
	if next<events.size() and float(events[next].beat)>beat+AHEAD+1.0:
		var next_bar := floori(float(events[next].beat)/4.0)+1
		_text("%02d 小节进" % next_bar,Vector2(right-100,cy+7),20,Color("938B9C"))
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
			var struck: bool = played[lane].has(index)
			var tint := col if at>=beat-.07 or struck else col.darkened(.48)
			var h := 10.0 if float(event.length)<.7 else 14.0
			var start := maxf(left,head)
			draw_rect(Rect2(start,cy-h*.5,maxf(2,tail-start),h),Color(tint,.70))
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

func _draw_stage_info(limit_x: float) -> void:
	var x := 41.0
	draw_rect(Rect2(x,53,235,88),Color(.065,.055,.085,.90))
	_text(section_name,Vector2(x+16,94),37,PAPER)
	_text("%02d  /  %d" % [bar,int(Clock.bars)],Vector2(x+18,128),25,GOLD,"num")
	var y := size.y-145
	var w := minf(480,limit_x-2*x)
	draw_rect(Rect2(x,y,w,93),Color(.057,.049,.082,.95))
	var ready := absf(guide_beat-beat)*Clock.beat_len<=.24
	draw_rect(Rect2(x,y,5,93),GOLD if ready else MUTED)
	draw_rect(Rect2(x+18,y+23,83,46),GOLD if ready else Color("443D50"))
	_text("空格",Vector2(x+31,y+56),29,INK if ready else PAPER)
	var message := "尾奏" if guide_lane<0 else str(tracks[guide_lane].label)
	_text(message,Vector2(x+117,y+53),39,PAPER)
	_text("现在按" if ready else "跟主拍",Vector2(x+121,y+80),20,GOLD)
