extends Control
## Four fixed lanes per musician. Notes travel down together with their sustain bars.
const Chart := preload("res://scripts/game/ensemble_chart.gd")
const INK := Color("#edf6f4")
const MUTED := Color("#a9bbbd")
const COLORS := [Color("#6dead1"),Color("#ffbd80")]
const PANEL := Color(.021,.041,.054,.94)
var show_session
var face := preload("res://assets/fonts/chinese.tres")

func setup(session) -> void:
	show_session = session

func label(pos: Vector2, s: String, px: int, color := INK, width := -1.0) -> void:
	draw_string(face,pos,s,HORIZONTAL_ALIGNMENT_LEFT,width,px,color)

func card(rect: Rect2) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_corner_radius_all(14)
	draw_style_box(style,rect)

func _draw() -> void:
	var e = show_session
	if e==null or e.stats.is_empty():
		return
	var beat: float = e.last_beat
	var bar := clampi(floori(beat/4)+1,1,100)
	var section: Dictionary = Clock.section_at(bar)
	card(Rect2(24,22,490,66))
	var heading := "双人合奏" if e.players==2 else "单人乐团"
	if e.replay:
		heading = "演奏回听"
	label(Vector2(46,51),"%s     %s"%[heading,section.get("name","")],22)
	label(Vector2(46,76),"第 %03d / 100 小节     ·     112 BPM"%bar,16,MUTED)
	draw_rect(Rect2(24,88,490*clampf(beat/400.0,0,1),3),COLORS[0])
	if not e.running or e.paused:
		var w := minf(820,size.x-80)
		var x := (size.x-w)/2
		var y := size.y*.33
		card(Rect2(x,y,w,190))
		label(Vector2(x+32,y+45),"暂停" if e.paused else "演出结束",31)
		for p in e.players:
			var s: Dictionary = e.stats[p]
			label(Vector2(x+32,y+87+p*40),"P%d   合拍 %d / %d     技巧句 %d / %d     表现控制 %d 次"%[
				p+1,s.hits,s.hits+s.miss,s.phrases,s.attempts,s.touch],21,COLORS[p])
		return
	var width := minf(620,(size.x-72)/2) if e.players==2 else minf(680,size.x-60)
	for p in e.players:
		var x: float = (size.x-width)/2 if e.players==1 else (size.x-2*width-20)/2+p*(width+20)
		_panel(e,p,beat,Vector2(x,size.y-338),width)
	if beat<0:
		label(Vector2(size.x*.5-49,size.y*.36),"倒数　%d"%ceili(-beat),32)
	elif Chart.in_rest(beat):
		label(Vector2(size.x*.5-70,size.y*.36),"全团休止",32)

func _panel(e,p: int,beat: float,pos: Vector2,w: float) -> void:
	var seat: String = e.seats[p]
	var accent: Color = COLORS[p]
	var pads := str(p+1)
	var keys: Array = ["F","G","H","J"] if p==0 else ["←","↓","↑","→"]
	var assist := "空格" if p==0 else "退格"
	var control := "Shift" if p==0 else "回车"
	if p in e.devices.values():
		keys = ["X","A","Y","B"]
		control = "RB / RT"
		assist = "LB"
	card(Rect2(pos,Vector2(w,315)))
	draw_rect(Rect2(pos+Vector2(0,17),Vector2(4,34)),accent)
	label(pos+Vector2(19,34),"P"+pads+"   "+str(Chart.SEATS[seat][0]),25,accent)
	var nxt := Chart.next_seat(beat,p)
	if not nxt.is_empty() and nxt[0]-beat <= 4:
		label(pos+Vector2(w*.48,32),"换席 → %s　%.1f 拍"%[Chart.SEATS[nxt[1]][0],nxt[0]-beat],19)
	else:
		label(pos+Vector2(w*.53,31),str(e.stats[p].message),17,MUTED,w*.45-10)
	var cue: Dictionary = {}
	var partner := false
	for task: Dictionary in e.chart.cues:
		if task.open>beat+3.75:
			break
		if task.end<=beat:
			continue
		if task.partner==seat and e.players==2:
			cue = task
			partner = true
			break
		if task.seat==seat and e._route_owner(task)==p:
			cue = task
			break
	var caption := "音符到线按键　·　长条按住　·　连线齐按"
	if e.availability[p]>beat:
		caption = "乐队代奏　·　按本席键申请接棒"
	elif not cue.is_empty():
		var progress: Dictionary = e.progress[p]
		var pretty: Array[String] = []
		for token: String in cue.gesture:
			var chord: Array[String] = []
			for letter in token:
				chord.append(keys["FGHJ".find(letter)])
			pretty.append("+".join(chord))
		var state: Dictionary = e.states.get(cue.id,{})
		if partner:
			caption = "同伴拨响后，按 "+control+" 收拢这根弦"
		elif beat<cue.open:
			caption = str(cue.title)+"　 "+" → ".join(pretty)
		elif beat<=cue.close and state.get("status","")=="waiting":
			var done: int = progress.get("index",0) if progress.get("cue","")==cue.id else 0
			caption = "现在准备　%s　 %d/%d　 %.1f 拍"%[" → ".join(pretty),done,pretty.size(),cue.close-beat]
		elif state.get("status","")=="miss":
			caption = "这句错过　·　听乐队，准备下一句"
		else:
			var intent: Array[String] = []
			for kind: String in cue.controls:
				if kind not in ["attack","first","last"]:
					intent.append(Chart.CONTROLS[kind])
			caption = str(cue.title)
			if "breath" in cue.controls:
				caption += "　·　末键松开收气"
			if not intent.is_empty():
				caption += "　·　"+control+" "+"/".join(intent)
	elif e.expression[p]>0:
		caption = "表现控制按下"
	label(pos+Vector2(19,64),caption,19,INK,w-38)
	if not cue.is_empty() and "first" in cue.controls and beat>=cue.open and beat<cue.at:
		label(pos+Vector2(19,76),"收招时按住 "+control+"，可单独加重这组音",12,MUTED)
	var start := pos+Vector2(18,81)
	var cell := (w-36)/4
	var line := start.y+150
	for lane in 4:
		var left := start.x+cell*lane
		draw_rect(Rect2(left,start.y,cell-3,154),Color(.10,.19,.21,.65) if (e.held[p]&(1<<lane)) else Color(.08,.12,.15,.8))
		if e.hold_ends[p].has(lane):
			var remain := clampf(float(e.hold_ends[p][lane])-beat,0,4)
			if remain>0:
				draw_rect(Rect2(left+cell*.38,line-remain*35,cell*.24,remain*35),accent.lightened(.18))
		label(Vector2(left+9,line+29),keys[lane]+"  "+str(Chart.lane_labels(seat,beat)[lane]),17,accent)
	draw_line(Vector2(start.x,line),Vector2(start.x+w-36,line),accent,2)
	for i in range(e.row_cursor[p],e.rows[p].size()):
		var r: Dictionary = e.rows[p][i]
		var delta := float(r.at)-beat
		if delta>4:
			break
		if delta<-.27 or r.special or r.seat!=seat or e.states.has(r.id):
			continue
		var y := line-delta*35
		for lane in 4:
			if int(r.mask)&(1<<lane):
				var cx := start.x+cell*(lane+.5)
				if r.hold:
					draw_rect(Rect2(cx-4,maxf(start.y,y-r.duration*35),8,minf(r.duration*35,y-start.y)),accent.darkened(.4))
				draw_rect(Rect2(cx-cell*.23,y-3,cell*.46,6),accent)
		if int(r.mask)&(int(r.mask)-1):
			var first := 0
			var last := 3
			while not (int(r.mask)&(1<<first)): first += 1
			while not (int(r.mask)&(1<<last)): last -= 1
			draw_line(Vector2(start.x+cell*(first+.5),y),Vector2(start.x+cell*(last+.5),y),accent,1)
	if not cue.is_empty() and beat>=cue.open and beat<cue.end:
		_phrase(e,p,beat,cue,partner,start,cell,line,accent)
		var fraction := clampf((beat-cue.open)/(cue.end-cue.open),0,1)
		draw_rect(Rect2(start.x,line+42,w-36,3),MUTED.darkened(.65))
		draw_rect(Rect2(start.x,line+42,(w-36)*fraction,3),accent)
	label(pos+Vector2(19,302),"%s 表现　　%s 辅助接招　　合拍 %d"%[control,assist,e.stats[p].hits],15,MUTED)

func _phrase(e, p: int, beat: float, cue: Dictionary, partner: bool, start: Vector2, cell: float, line: float, accent: Color) -> void:
	var state: Dictionary = e.states.get(cue.id,{})
	if beat<cue.at and not partner:
		var seq: Dictionary = e.progress[p]
		var count: int = seq.get("index",0) if seq.get("cue","")==cue.id else 0
		if state.get("status","")=="armed":
			count = cue.masks.size()
		for i in cue.masks.size():
			var y: float = line-20-i*28
			var color := accent if i==count else (accent.darkened(.25) if i<count else MUTED.darkened(.52))
			for lane in 4:
				if int(cue.masks[i])&(1<<lane):
					var pos := Vector2(start.x+(lane+.5)*cell,y)
					draw_circle(pos,9,color)
					if i==count:
						draw_arc(pos,14,0,TAU,24,accent,2,true)
		return
	if state.get("status","")=="miss":
		return
	# Display the authored attacks, including simultaneous mallets and fixed changes of bow.
	var spec: Dictionary = Chart.SCORE.data.phrases[cue.phrase]
	var length := maxf(.1,cue.end-cue.at)
	var width := cell*4-20
	var origin := Vector2(start.x+10,line-58)
	draw_line(origin,origin+Vector2(width,0),MUTED.darkened(.5))
	for group: Dictionary in spec.groups:
		for note: Array in group.notes:
			var x: float = origin.x+note[0]/length*width
			var h: float = 12+float(note[3])*26
			var color := accent if beat>=cue.at+note[0] else MUTED.darkened(.32)
			draw_line(Vector2(x,origin.y-h),Vector2(x,origin.y+h*.25),color,3,true)
	var phase := clampf((beat-cue.at)/length,0,1)
	draw_circle(origin+Vector2(phase*width,0),6,INK)
	for v: Dictionary in e.voices.active.values():
		if v.cue!=cue.id or beat<v.at or v.kind=="attack":
			continue
		var amount := clampf((v.gate-beat)/maxf(.01,v.end-v.at),0,1)
		var x := start.x+10
		var openness := clampf(.5+v.shape*.32+v.value*.45,0,1)
		draw_rect(Rect2(x,line-18,width*amount,4+openness*6),accent)
		break
