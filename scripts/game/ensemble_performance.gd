extends Node3D
## One transport, one owner per task, independently controllable sound groups.
signal sounded(id: String, seat: String, owner: int, beat: float)
signal round_ended
const Chart := preload("res://scripts/game/ensemble_chart.gd")
const Voices := preload("res://scripts/game/ensemble_voices.gd")
const Band := preload("res://scripts/game/phrase_band.gd")
const KEYSETS := [[KEY_F,KEY_G,KEY_H,KEY_J,KEY_SHIFT],[KEY_LEFT,KEY_DOWN,KEY_UP,KEY_RIGHT,KEY_KP_0]]
const PAD := [JOY_BUTTON_X,JOY_BUTTON_A,JOY_BUTTON_Y,JOY_BUTTON_B,JOY_BUTTON_RIGHT_SHOULDER]
const LOOKAHEAD := .10
var chart := Chart.new()
var voices := Voices.new()
var band := Band.new()
var players := 1
var seats: Array = []
var stats: Array = []
var rows: Array = []
var row_cursor := [0,0]
var held := [0,0]
var blocked_keys := [0,0]
var expression := [0.0,0.0]
var wind_tail := [{},{}]
var assist_down := [false,false]
var pedal_cue := ["",""]
var progress := [{},{}]
var hold_ends := [{},{}]
var long_notes := [{},{}]
var availability := [-INF,-INF]
var devices := {}
var states := {}
var count_in := -4.0
var last_beat := -4.0
var first_bar := 1
var running := false
var paused := false
var replay := false
var take: Array = []
var _replay_index := 0
var _reference := 0
var _group := 0
var _attack := 0
var _rest := false
var _venue: Stage
var _camera: CamRig

func start(camera: CamRig, venue: Stage, count: int) -> void:
	players = count
	_venue = venue
	_camera = camera
	add_child(band)
	add_child(voices)
	voices.prepare(chart.groups)
	band.note_played.connect(_animate)
	for issue in chart.errors:
		push_error(issue)
	for device in Input.get_connected_joypads():
		_bind_pad(device)
	Input.joy_connection_changed.connect(_on_pad)
	Clock.song_finished.connect(_finish)
	Clock.section_changed.connect(_section_changed)
	%Pause.pressed.connect(toggle_pause)
	%Again.pressed.connect(func(): begin(1))
	%Listen.pressed.connect(func(): begin(first_bar,true))
	%Section.pressed.connect(_practice_last)
	%Leave.pressed.connect(func(): get_parent()._leave_rehearsal())
	%Board.setup(self)
	get_viewport().size_changed.connect(_resize)
	_resize()
	begin(1)

func _section_changed(section: Dictionary) -> void:
	if running:
		G.set_palette(section.pal)

func _resize() -> void:
	var size_px := get_viewport().get_visible_rect().size
	var factor := minf(size_px.x/1280,size_px.y/720)
	if factor > 0:
		%Layout.scale = Vector2.ONE*factor
		%Layout.size = size_px/factor

func _practice_last() -> void:
	var target := 31
	for s: Dictionary in stats:
		if s.last_bar>0:
			target = s.last_bar
	begin(maxi(1,target-1))

func _bind_pad(device: int) -> void:
	for slot: int in ([1,0] if players==2 else [0]):
		if not slot in devices.values():
			devices[device] = slot
			break

func _on_pad(device: int, connected: bool) -> void:
	if connected:
		_bind_pad(device)
		if devices.has(device) and running and not replay:
			_device_change(devices[device],true,last_beat)
	elif devices.has(device):
		var slot: int = devices[device]
		devices.erase(device)
		if running and not replay:
			_device_change(slot,false,last_beat)

func _device_change(slot: int, connected: bool, beat: float) -> void:
	if not replay:
		take.append([beat,slot,6,1 if connected else 0])
	_reset_hands(slot,beat)
	availability[slot] = ceilf((beat+4)/4)*4 if connected else INF
	if not connected:
		for cue in chart.cues:
			var s: Dictionary = states.get(cue.id,{})
			if s.get("owner",-1)==slot and s.status=="waiting":
				s.owner = -1
				s.status = "auto"

func begin(bar: int, listen := false) -> void:
	band.stop()
	voices.stop()
	first_bar = bar
	replay = listen
	if not listen:
		take.clear()
	_replay_index = 0
	states.clear()
	paused = false
	_rest = false
	count_in = (bar-1)*4.0-(4.0 if bar==1 else 0.0)
	last_beat = count_in
	_reference = 0
	_group = 0
	_attack = 0
	while _reference<chart.ordinary.size() and chart.ordinary[_reference].at<maxf(0,count_in):
		_reference += 1
	while _group<chart.groups.size() and chart.groups[_group].at<maxf(0,count_in):
		_group += 1
	while _attack<chart.attacks.size() and chart.attacks[_attack].at<maxf(0,count_in):
		_attack += 1
	rows = [[],[]]
	stats = []
	seats.clear()
	for slot in players:
		availability[slot] = -INF
		held[slot] = 0
		blocked_keys[slot] = 0
		expression[slot] = 0
		assist_down[slot] = false
		wind_tail[slot] = {}
		pedal_cue[slot] = ""
		long_notes[slot] = {}
		hold_ends[slot] = {}
		progress[slot] = {}
		row_cursor[slot] = 0
		stats.append({"hits":0,"miss":0,"phrases":0,"attempts":0,"touch":0,"last_bar":0,"message":"就位"})
		seats.append("")
		for row in chart.tasks:
			if row.at>=maxf(0,count_in) and _route_owner(row)==slot:
				rows[slot].append(row)
	_venue.set_performing(true)
	_venue.show_poster("乐团合奏","", "cn")
	_camera.live = true
	_camera.set_view("stage")
	_clock_pause(false)
	Clock.set_bed_volume(0)
	Clock.start_song(bar)
	running = true
	%Pause.show()
	%Pause.text = "暂停  P"
	%Results.hide()
	_step(count_in,0)

func _route_owner(task: Dictionary) -> int:
	if task.get("backing",false):
		return -1
	for slot in players:
		if Chart.seat_at(task.at,slot) != task.seat:
			continue
		if task.special and Chart.seat_at(task.open,slot) != task.seat:
			continue
		return slot
	return -1

func _owner(task: Dictionary) -> int:
	var slot := _route_owner(task)
	if slot>=0 and availability[slot] <= task.open:
		return slot
	return -1

func _process(dt: float) -> void:
	if not running or paused:
		return
	var beat := maxf(last_beat,Clock.beat)
	if replay:
		while _replay_index<take.size() and take[_replay_index][0]<=beat:
			var event: Array = take[_replay_index]
			_step(event[0],0)
			_dispatch(event[1],event[2],event[3],event[0],event[4] if event.size()>4 else event[0])
			_replay_index += 1
	_step(beat,dt)

func _step(beat: float, dt: float) -> void:
	last_beat = beat
	for p in players:
		var seat := Chart.seat_at(beat,p)
		if seats[p]!=seat:
			_reset_hands(p,beat,false)
			seats[p] = seat
			stats[p].message = "接棒"
			if p==0:
				_camera.subject = _venue.focus_instrument(seat)
	var silence := Chart.in_rest(beat)
	if silence!=_rest:
		_rest = silence
		Clock.set_bed_volume(-80 if silence else 0)
		if silence:
			band.stop()
			voices.stop()
	for cue in chart.cues:
		if cue.open > beat:
			break
		if cue.at < maxf(0,count_in) or cue.end < last_beat-4:
			continue
		if not states.has(cue.id):
			var owner := _owner(cue) if cue.open>=count_in else -1
			states[cue.id] = {"owner":owner, "status":"auto" if owner<0 else "waiting","shape":0.0}
		var s: Dictionary = states[cue.id]
		if s.status=="waiting" and beat>cue.close:
			s.status = "miss"
			_mark(s.owner,false,true,cue)
	# Prepare fixed stems against the common clock; all attacks inside each stem are sample-spaced.
	while _group<chart.groups.size() and chart.groups[_group].at<=beat+LOOKAHEAD:
		var g: Dictionary = chart.groups[_group]
		var s: Dictionary = states.get(g.cue,{})
		if not Chart.in_rest(g.at) and s.get("status","") in ["armed","auto"]:
			voices.start_group(g,s.owner,s.shape,beat,Clock.beat_len,s.get("strengths",[]))
		_group += 1
	while _reference<chart.ordinary.size() and chart.ordinary[_reference].at<=beat:
		var row: Dictionary = chart.ordinary[_reference]
		var owner := _owner(row)
		if owner<0 and not silence and not states.has(row.id):
			_sound_ref(row,-1,beat)
		_reference += 1
	while _attack<chart.attacks.size() and chart.attacks[_attack].at<=beat:
		var a: Dictionary = chart.attacks[_attack]
		var s: Dictionary = states.get(a.cue,{})
		if not silence and s.get("status","") in ["armed","auto"]:
			sounded.emit(a.id,a.seat,s.owner,a.at)
			var member = _venue.members[_role(a.seat)]
			member.play(posmod(int(a.pitch),4),a.velocity,1)
			_venue.strike(member,a.velocity)
		_attack += 1
	for p in players:
		while row_cursor[p]<rows[p].size():
			var row: Dictionary = rows[p][row_cursor[p]]
			var expiry: float = row.close if row.special else row.close+maxf(0,float(G.offset_ms)*.001/Clock.beat_len)
			if expiry >= beat:
				break
			if not row.special and not states.has(row.id) and _owner(row)==p:
				states[row.id] = {"status":"miss","owner":p}
				_mark(p,false,false,row)
			row_cursor[p] += 1
		for cue in chart.cues:
			if cue.at>beat:
				break
			if cue.end<=beat or not states.has(cue.id) or states[cue.id].owner != p:
				continue
			if expression[p]!=0:
				voices.expression(cue.id,expression[p],beat,Clock.beat_len,pedal_cue[p]==cue.id)
	voices.advance(beat,Clock.beat_len)
	band.advance(dt)
	%Board.queue_redraw()

func _sound_ref(row: Dictionary, owner: int, beat: float) -> int:
	var id := band.sound(row.part,row.duration*Clock.beat_len,.82,"auto" if owner<0 else "live",
		maxf(0,(beat-row.at)*Clock.beat_len) if owner<0 else 0.0)
	states[row.id] = {"status":"auto" if owner<0 else "hit","owner":owner}
	sounded.emit(row.id,row.seat,owner,row.at)
	return id

static func _role(seat: String) -> String:
	return {"drums":"drummer","shaker":"drummer","keys":"keys","marimba":"keys","chords":"keys",
		"bass":"bass"}.get(seat,"guitar")

func _animate(role: String,lane: float,force: float) -> void:
	if _venue.members.has(role):
		_venue.members[role].play(lane,force,1)

func _mark(p: int, success: bool, special: bool, row: Dictionary) -> void:
	var s: Dictionary = stats[p]
	if success:
		s.hits += 1
	else:
		s.miss += 1
	if special:
		s.attempts += 1
		s.phrases += int(success)
		s.last_bar = floori(row.at/4)+1
	s.message = ("接到 " if success else "错过 ")+str(row.get("title","音符"))

func _reset_hands(slot: int, beat: float, reset_edges := true) -> void:
	if reset_edges:
		for id: int in long_notes[slot].values():
			band.release(id)
	long_notes[slot].clear()
	hold_ends[slot].clear()
	progress[slot] = {}
	wind_tail[slot] = {}
	_control(slot,0,beat,false)
	if reset_edges:
		assist_down[slot] = false
		blocked_keys[slot] = 0
	else:
		blocked_keys[slot] |= held[slot]
	held[slot] = 0

func _control(slot: int, value: float, beat: float, fresh: bool) -> void:
	expression[slot] = value
	if value<.5:
		pedal_cue[slot] = ""
	for cue in chart.cues:
		if cue.at>beat:
			break
		if cue.end<=beat or not states.has(cue.id):
			continue
		var s: Dictionary = states[cue.id]
		var partner: bool = cue.partner!="" and players==2 and Chart.seat_at(beat,slot)==cue.partner
		if (s.owner!=slot and not partner) or (cue.partner!="" and players==2 and not partner):
			continue
		if voices.expression(cue.id,value,beat,Clock.beat_len,fresh) and fresh:
			if "pedal" in cue.controls and value>=.5:
				pedal_cue[slot] = cue.id
			stats[slot].touch += 1
			stats[slot].message = "已控制 "+str(cue.title)

func _dispatch(slot: int, action: int, value: float, beat: float, judged: float) -> void:
	if action==7:
		var fresh: bool = value>0 and not assist_down[slot]
		assist_down[slot] = value>0
		if fresh:
			for cue in chart.cues:
				if cue.open>beat:
					break
				var s: Dictionary = states.get(cue.id,{})
				if judged>=cue.open and beat<=cue.close and s.get("owner",-1)==slot and s.status=="waiting":
					s.status = "armed"
					s.shape = 0.0
					_mark(slot,true,true,cue)
					break
		return
	if action==6:
		_device_change(slot,value>0,beat)
		return
	if action==5:
		_reset_hands(slot,beat)
		return
	if action==4:
		_control(slot,value,beat,expression[slot]<.5 and value>=.5)
		return
	var bit := 1<<action
	if value<=0:
		var seq: Dictionary = progress[slot]
		if (int(seq.get("overlap_mask",0))&bit)!=0:
			seq.overlap = beat-seq.overlap_start
			seq.overlap_mask = 0
		if wind_tail[slot].get("lane",-1)==action:
			if voices.end_breath(wind_tail[slot].cue,beat,Clock.beat_len):
				stats[slot].touch += 1
				stats[slot].message = "管乐收气"
			wind_tail[slot] = {}
		blocked_keys[slot] &= ~bit
		held[slot] &= ~bit
		if long_notes[slot].has(action):
			band.release(long_notes[slot][action])
			long_notes[slot].erase(action)
			hold_ends[slot].erase(action)
		return
	if (held[slot]|blocked_keys[slot])&bit:
		return
	held[slot] |= bit
	for cue in chart.cues:
		if cue.open>beat:
			break
		if beat>cue.close or judged<cue.open or not states.has(cue.id):
			continue
		var s: Dictionary = states[cue.id]
		if s.owner!=slot:
			continue
		if s.status=="waiting":
			_gesture(cue,s,slot,bit,beat,value)
		return
	var closest: Dictionary = {}
	var distance := INF
	for i in range(row_cursor[slot],rows[slot].size()):
		var row: Dictionary = rows[slot][i]
		if row.at>judged+.3:
			break
		if row.seat!=seats[slot] or row.special or states.has(row.id) or _owner(row)!=slot or not (int(row.mask)&bit):
			continue
		var gap := absf(judged-row.at)
		if gap<=.3 and gap<distance and (held[slot]&row.mask)==row.mask:
			closest = row
			distance = gap
	if not closest.is_empty():
		var id := _sound_ref(closest,slot,beat)
		if closest.hold:
			for lane in 4:
				if int(closest.mask)&(1<<lane):
					long_notes[slot][lane] = id
					hold_ends[slot][lane] = closest.end
		_mark(slot,true,false,closest)

func _gesture(cue: Dictionary,s: Dictionary,p: int,bit: int,beat: float,strength: float) -> void:
	var seq: Dictionary = progress[p]
	if seq.get("cue","")!=cue.id:
		seq = {"cue":cue.id,"index":0,"times":[],"strengths":[],"partial":0}
		progress[p] = seq
	var expected: int = cue.masks[seq.index]
	if not (expected&bit):
		seq.index = 0
		seq.times.clear()
		seq.strengths.clear()
		seq.partial = 0
		expected = cue.masks[0]
	if not (expected&bit):
		return
	seq.partial |= bit
	if (held[p]&expected)!=expected or (seq.partial&expected)!=expected:
		return
	seq.partial = 0
	if (expected & (expected-1))!=0:
		seq.overlap_mask = expected
		seq.overlap_start = beat
		seq.erase("overlap")
	seq.times.append(beat)
	seq.strengths.append(clampf(strength+.30*float(expression[p]),0,1))
	seq.index += 1
	if seq.index < cue.masks.size():
		return
	var times: Array = seq.times
	if times.size()>=3:
		var mean_interval: float = (times[-1]-times[0])/(times.size()-1)
		s.shape = clampf(((times[1]-times[0])-(times[-1]-times[-2]))/maxf(.01,mean_interval),-1,1)
	elif times.size()==2 and seq.has("overlap_start"):
		var duration: float = seq.get("overlap",beat-seq.overlap_start)
		s.shape = clampf((duration-.5)*4,-1,1)
	elif cue.partner!="":
		s.shape = clampf(float(expression[p])*2-0.5,-1,1)
	s.status = "armed"
	s.strengths = seq.strengths
	if "breath" in cue.controls:
		wind_tail[p] = {"cue":cue.id,"lane":"FGHJ".find(cue.gesture[-1])}
	_mark(p,true,true,cue)
	progress[p] = {}

func input_at(slot: int, action: int, value: float, beat: float) -> void:
	if not running or paused or replay or slot>=players:
		return
	beat = maxf(beat,last_beat)
	if availability[slot]==INF:
		_device_change(slot,true,beat)
	_step(beat,0)
	var judged := beat - float(G.offset_ms)*.001/Clock.beat_len if action<4 or action==7 else beat
	take.append([beat,slot,action,value,judged])
	_dispatch(slot,action,value,beat,judged)

func play_input(ev: InputEvent) -> void:
	var beat := Clock.time_to_beat(Clock.now())
	if ev is InputEventKey and not ev.echo:
		if ev.pressed and ev.keycode==KEY_P:
			toggle_pause()
			return
		for p in players:
			var i: int = KEYSETS[p].find(ev.keycode)
			if ev.keycode==([KEY_SPACE,KEY_BACKSPACE][p]):
				i = 7
			if p==1 and ev.keycode==KEY_ENTER:
				i = 4
			if i>=0:
				input_at(p,i,(.7 if i<4 else 1.0) if ev.pressed else 0.0,beat)
				return
	elif ev is InputEventJoypadButton and devices.has(ev.device):
		var i := PAD.find(ev.button_index)
		if ev.button_index==JOY_BUTTON_LEFT_SHOULDER:
			i = 7
		if ev.button_index==JOY_BUTTON_START and ev.pressed:
			toggle_pause()
		elif i>=0:
			input_at(devices[ev.device],i,(.7 if i<4 else 1.0) if ev.pressed else 0.0,beat)
	elif ev is InputEventJoypadMotion and devices.has(ev.device) and ev.axis==JOY_AXIS_TRIGGER_RIGHT:
		var v := clampf(ev.axis_value,0,1)
		input_at(devices[ev.device],4,v,beat)

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and running and not replay:
		for p in players:
			take.append([last_beat,p,5,0])
			_reset_hands(p,last_beat)

func _clock_pause(on: bool) -> void:
	Clock.pause_transport(on)
	voices.pause_voices(on)
	band.pause_voices(on)

func toggle_pause() -> void:
	if not running:
		return
	if not paused:
		for p in players:
			if not replay:
				take.append([last_beat,p,5,0])
				_reset_hands(p,last_beat)
	paused = not paused
	_clock_pause(paused)
	%Pause.text = "继续  P" if paused else "暂停  P"
	%Board.queue_redraw()

func _finish() -> void:
	if not running:
		return
	_step(404,0)
	running = false
	band.stop()
	voices.stop()
	Clock.set_bed_volume(0)
	Clock.start_idle()
	_camera.set_view("results")
	%Pause.hide()
	%Results.show()
	%Board.queue_redraw()
	round_ended.emit()

func close() -> void:
	running = false
	_clock_pause(false)
	band.stop()
	voices.stop()
	Clock.set_bed_volume(0)
	Clock.start_idle()
	_camera.live = false
	_camera.subject = null
	_venue.set_performing(false)
	queue_free()
