extends SceneTree
## Exercise the normal title route, actual input decoder, score ownership and local audio handles.
const Chart := preload("res://scripts/game/ensemble_chart.gd")
var errors: Array[String] = []
var heard := {}
var seats_seen := {}
var clock: Node
var e
var main
var snapshot := {}
var all_passes := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not errors.has(message):
		errors.append(message)
		push_error(message)

func key(code: int, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = down
	main._input(ev)

func sync(beat: float) -> void:
	clock.t = clock.beat_to_time(beat)
	clock.beat = beat
	clock._stamp_us = Time.get_ticks_usec()

func record(id: String, seat: String, owner: int, at: float) -> void:
	check(not heard.has(id),"Event sounded twice: "+id)
	heard[id] = [seat,owner,at]

func open_mode(count: int) -> void:
	if count==1:
		key(KEY_ENTER,true)
	else:
		main.actions_layer.get_node("Actions/Duo").pressed.emit()
	e = main.performance
	e.sounded.connect(record)
	check(e.players==count and e.running,"Title could not open requested mode")
	check(e.chart.errors.is_empty(),"Invalid source replacement: "+str(e.chart.errors))
	clock._bed.stop()
	heard.clear()

func create_take() -> Array:
	var events: Array = []
	for p in e.players:
		for row: Dictionary in e.rows[p]:
			if row.special:
				var at: float = row.open+.12
				for mask: int in row.masks:
					for lane in 4:
						if mask&(1<<lane): events.append([at,p,lane,1])
					for lane in 4:
						if mask&(1<<lane): events.append([at+.055,p,lane,0])
					at += .29
			else:
				for lane in 4:
					if int(row.mask)&(1<<lane):
						events.append([row.at,p,lane,1])
						events.append([row.at+.12,p,lane,0])
	# Stable tie-break gives release prior to press at the same tick.
	events.sort_custom(func(a,b): return a[0]<b[0] if a[0]!=b[0] else a[3]<b[3])
	return events

func perform(count: int, play: bool) -> void:
	open_mode(count)
	var events: Array = create_take() if play else []
	var cursor := 0
	var beat := -4.0
	seats_seen.clear()
	# Simulate transport frames (not a teleport to bar 100). Replay below uses a different frame rate.
	var step: float = 1.0/(30*clock.beat_len)
	while beat < 403:
		while cursor<events.size() and events[cursor][0]<=beat:
			var ev: Array = events[cursor]
			sync(ev[0])
			var code: int = e.KEYSETS[ev[1]][ev[2]]
			key(code,ev[3]>0)
			cursor += 1
		sync(beat)
		e._process(1.0/30)
		seats_seen[e.seats[0]] = true
		beat += step
	clock.song_finished.emit()
	check(not e.running and e.get_node("%Results").visible,"Did not reach results")
	check(seats_seen.size()==10,"Solo route does not cover ten seats")
	for p in count:
		var s: Dictionary = e.stats[p]
		check(s.hits>0 and s.miss==0 if play else s.hits==0 and s.miss>0,
			"Scoring %s/%s/P%d: %s"%[count,play,p,s])
	for row: Dictionary in e.chart.ordinary:
		var owner: int = e._owner(row)
		var expected: bool = play or owner<0
		check(heard.has(row.id)==expected, "Reference ownership: "+row.id)
		if heard.has(row.id):
			check(heard[row.id][1]==owner,"Wrong reference owner: "+row.id)
	for a: Dictionary in e.chart.attacks:
		var info: Dictionary = e.states[a.cue]
		check(heard.has(a.id)==(play or info.owner<0),"Authored attack ownership: "+a.id)
		if heard.has(a.id):
			check(heard[a.id][1]==info.owner,"Wrong attack owner: "+a.id)
	for event: Array in heard.values():
		check(not Chart.in_rest(event[2]),"Event inside whole-band rest")
	check(heard.has("drums@58560/kit_kick") and heard.has("drums@59520/kit_kick") and heard.has("keys@59520/keys_hook_3_0"),
		"Missing concurrent original kick/keys at 122/124")
	if play and count==2:
		snapshot = heard.duplicate(true)
		var score: Array = e.stats.duplicate(true)
		for fps in [60,120]:
			heard.clear()
			e.get_node("%Listen").pressed.emit()
			e._process(0)
			beat = -4
			while beat<403:
				sync(beat)
				e._process(1.0/fps)
				beat += 1.0/(fps*clock.beat_len)
			clock.song_finished.emit()
			check(heard==snapshot,"%d FPS replay changed attacks or ownership"%fps)
			check(e.stats==score,"%d FPS replay score differs: %s"%[fps,e.stats])

	print("ensemble players=",count," played=",play," emitted=",heard.size()," stats=",e.stats)
	key(KEY_ESCAPE,true)
	await process_frame
	check(main.performance==null and main.menu.visible,"Could not return to title")
	all_passes += 1

func move(beat: float) -> void:
	sync(beat)
	e._process(1.0/60)

func stroke(p: int,lane: int,at: float) -> void:
	e.input_at(p,lane,1,at)
	e.input_at(p,lane,0,at+.03)

func cue_for(name_: String, at: float) -> Dictionary:
	for c: Dictionary in e.chart.cues:
		if c.phrase==name_ and c.at==at: return c
	return {}

func arm(p: int,c: Dictionary) -> void:
	var at: float = c.open+.1
	for mask: int in c.masks:
		for lane in 4:
			if mask&(1<<lane): e.input_at(p,lane,1,at)
		for lane in 4:
			if mask&(1<<lane): e.input_at(p,lane,0,at+.04)
		at += .34
	check(e.states[c.id].status=="armed","Could not arm "+c.id)

func group_for(c: Dictionary,kind: String) -> Dictionary:
	for v: Dictionary in e.voices.active.values():
		if v.cue==c.id and v.kind==kind:
			return v
	return {}

func controls() -> void:
	open_mode(2)
	# A partial chord does not survive focus loss, a repeated press does not make two steps.
	var knock := cue_for("knock",0)
	e.input_at(0,1,1,-1.9)
	e.input_at(0,1,1,-1.8)
	check(e.progress[0].index==1,"Held key advanced twice")
	e._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(e.progress[0].is_empty(),"Focus loss retained half gesture")
	arm(0,knock)
	var orbit := cue_for("orbit",122)
	arm(0,orbit)
	move(124.02)
	e.input_at(1,4,1,124.04)
	var cymbal := group_for(orbit,"choke")
	check(cymbal.gate==126,"Other player choked cymbal")
	e.input_at(0,4,1,124.08)
	check(is_equal_approx(cymbal.gate,124.25),"Early choke removed metal attack or failed")
	check(heard.has("drums@59520/kit_kick"),"Choke removed same-beat kick")
	var mallet := cue_for("mallets",178)
	var piano := cue_for("reply",180)
	arm(1,mallet)
	arm(0,piano)
	move(180.01)
	var pedal := group_for(piano,"pedal")
	e.input_at(0,4,1,180.12)
	check(pedal.gate==181.5,"Pedal failed to prolong live chord")
	e.input_at(0,4,0,180.8)
	check(pedal.gate<181,"Pedal release failed")
	move(181.51)
	move(181.8)
	e.input_at(0,4,1,181.84)
	check(group_for(piano,"pedal").is_empty(),"Late pedal revived dead chord")
	var shared := cue_for("string",213)
	arm(0,shared)
	move(213.05)
	var string := group_for(shared,"shared")
	e.input_at(0,4,1,213.09)
	check(string.gate==shared.end,"Plucker stole partner's damping role")
	e.input_at(1,4,1,213.52)
	check(string.gate<214 and e.stats[1].touch>0,"Partner failed to damp shared string")
	var reed := cue_for("bellows",272)
	var bow := cue_for("arco",275.5)
	arm(0,reed)
	arm(1,bow)
	move(275.51)
	e.input_at(0,4,.91,275.6)
	e.input_at(1,4,.21,275.6)
	check(is_equal_approx(group_for(reed,"pressure").value,.91) and is_equal_approx(group_for(bow,"bow").value,.21),"Reed and bow controls crossed")
	check(is_equal_approx(float(reed.end)-bow.at,1),"A4 overlap differs from one beat")
	# Transfer a lost device to the author, rejoin only after a complete preview.
	e._bind_pad(77)
	var slot: int = e.devices[77]
	e._on_pad(77,false)
	check(e.availability[slot]==INF,"Disconnected seat still claims music")
	e._on_pad(77,true)
	check(e.availability[slot]>e.last_beat,"New device claimed past notes")
	move(280)
	e.input_at(0,0,1,283.9)
	move(284.01)
	check(e.held[0]==0 and (e.blocked_keys[0]&1)!=0,"Held lane leaked to next instrument")
	e.input_at(0,0,0,284.02)
	move(290)
	e.toggle_pause()
	var frozen: float = e.last_beat
	e.input_at(0,2,1,291)
	e._process(1)
	check(e.last_beat==frozen and e.paused,"Pause advanced score")
	e.toggle_pause()
	key(KEY_ESCAPE,true)
	await process_frame


func pad(device: int, button: int, down: bool, beat: float) -> void:
	sync(beat)
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = button
	ev.pressed = down
	main._input(ev)

func hear_variations() -> void:
	open_mode(2)
	# Device IDs need not be contiguous. In a keyboard + pad duet the first pad is P2.
	for id in e.devices.keys():
		e.devices.erase(id)
	e._bind_pad(41)
	e._bind_pad(96)
	pad(41,JOY_BUTTON_LEFT_SHOULDER,true,-1.5)
	check(e.states[cue_for("knock",0).id].status=="waiting","P2 pad armed P1's phrase")
	pad(96,JOY_BUTTON_LEFT_SHOULDER,true,-1.4)
	check(e.states[cue_for("knock",0).id].status=="armed","P1 assist could not arm authored phrase")
	pad(41,JOY_BUTTON_LEFT_SHOULDER,false,-1.3)
	var bass := cue_for("walk",24)
	arm(1,bass)
	move(28.01)
	e.input_at(1,4,1,28.36)
	check(group_for(bass,"damp").gate<29,"Bass dead stroke / root damping missing")
	e.input_at(1,4,0,28.5)
	var wind := cue_for("tongue",68)
	arm(0,wind)
	move(69.2)
	var breath := group_for(wind,"breath")
	check(not breath.is_empty(),"No controllable flute tail")
	var dark: float = breath.players[1].volume_db
	e.input_at(0,4,1,69.42)
	move(69.5)
	check(breath.players[1].volume_db>dark+3,"Wind input did not open breath layer")
	var shaker := cue_for("shakes",108)
	arm(0,shaker)
	move(110.1)
	var grain := group_for(shaker,"energy")
	var low: float = grain.players[1].volume_db
	e.input_at(0,4,1,110.22)
	move(110.3)
	check(grain.players[1].volume_db>low+3,"Shaker energy had no audible-layer gain")
	move(111.1)
	check(e.voices.active.is_empty() and e.band.active.is_empty() and clock._bed.volume_db<=-80,"Whole-band rest did not silence all sources")
	move(111.94)
	move(112)
	check(not group_for(cue_for("land_f",112),"damp").is_empty(),"First bass after rest was lost during pre-roll")
	var mallets := cue_for("mallets",160)
	e.input_at(0,0,1,158.1)
	e.input_at(0,2,1,158.2)
	e.input_at(0,0,0,159.01)
	e.input_at(0,2,0,159.01)
	stroke(0,3,159.21)
	check(e.states[mallets.id].shape>.9,"Mallet pair and high note lack separate accents")
	var guitar := cue_for("theme",288)
	arm(0,guitar)
	move(290.51)
	var pick := group_for(guitar,"vibrato")
	e.input_at(0,4,1,290.55)
	move(290.62)
	check(absf(float(pick.players[1].pitch_scale)-1)>.003,"Wrist control did not change the sounding guitar")
	e.input_at(0,4,0,290.8)
	var harp := cue_for("cascade",392.5)
	arm(0,harp)
	move(396.01)
	e.input_at(0,4,1,396.45)
	check(group_for(harp,"damp").gate<397,"Harp tail did not damp")
	key(KEY_ESCAPE,true)
	await process_frame

func natural_transport(count: int) -> void:
	open_mode(count)
	var sections := {}
	for frame in 7100:
		if not e.running:
			break
		clock._bed.stop()
		sections[clock.section_at(clampi(clock.bar,1,100)).key] = true
		await process_frame
	check(not e.running and e.get_node("%Results").visible and sections.size()==9,
		"Natural song clock did not finish all nine sections for %d players"%count)
	heard.clear()
	e.get_node("%Section").pressed.emit()
	check(e.running and e.first_bar>=97 and e.take.is_empty(),"Section retry retained previous take")
	key(KEY_ESCAPE,true)
	await process_frame

func run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	main = current_scene
	clock = root.get_node("Clock")
	for count in [1,2]:
		for play in [false,true]:
			await perform(count,play)
	await controls()
	await hear_variations()
	for count in [1,2]:
		await natural_transport(count)
	main.queue_free()
	e = null
	await process_frame
	# Fixed-FPS advances song time faster than the OS audio thread drains its last buffers.
	var drain_until := Time.get_ticks_msec()+250
	while Time.get_ticks_msec()<drain_until:
		OS.delay_msec(2)
		await process_frame
	print("ENSEMBLE full runs=",all_passes," failures=",errors.size())
	quit(0 if errors.is_empty() else 1)
