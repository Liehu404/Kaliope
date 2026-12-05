extends Node
## A handle owns exactly two phase-aligned stems and its own articulation envelope.
const PREFIX := .18
const RELEASE := .025
var streams := {}
var pool: Array[AudioStreamPlayer] = []
var active := {}
var peak_groups := 0

func prepare(groups: Array) -> void:
	for g: Dictionary in groups:
		if not streams.has(g.stem):
			streams[g.stem] = [load("res://audio/ensemble/%s_soft.ogg"%g.stem),
				load("res://audio/ensemble/%s_open.ogg"%g.stem)]
	for i in 24:
		var player := AudioStreamPlayer.new()
		player.bus = "Inst"
		add_child(player)
		pool.append(player)

func start_group(g: Dictionary, owner: int, shape: float, now: float, beat_len: float, strengths: Array = []) -> void:
	if now >= g.end or active.has(g.id):
		return
	var v := {"players":[], "at":g.at, "end":g.end, "gate":g.end, "kind":g.control,
		"owner":owner, "cue":g.cue, "shape":shape, "value":0.0, "smooth":0.0, "updated":now, "caught":false, "released":false, "accent_db":0.0}
	if not strengths.is_empty() and g.control in ["first","last"]:
		var strength: float = strengths[0] if g.control=="first" else strengths[-1]
		v.accent_db = (strength-.7)*14
	if g.control=="pedal":
		v.gate = minf(g.end, g.at+.25)
	var offset := maxf(0,PREFIX+(now-g.at)*beat_len)
	for i in 2:
		var p: AudioStreamPlayer
		if not pool.is_empty():
			p = pool.pop_back()
		else:
			p = AudioStreamPlayer.new()
			p.bus = "Inst"
			add_child(p)
		p.stream = streams[g.stem][i]
		p.pitch_scale = 1
		v.players.append(p)
	_mix(v,now,beat_len)
	for p: AudioStreamPlayer in v.players:
		p.play(offset)
	active[g.id] = v
	peak_groups = maxi(peak_groups,active.size())

func expression(cue_id: String, value: float, beat: float, beat_len: float, fresh: bool) -> bool:
	var changed := false
	for v: Dictionary in active.values():
		if v.cue != cue_id or beat < v.at or beat >= v.gate:
			continue
		match v.kind:
			"choke","damp","shared":
				if not fresh or value < .5 or v.released:
					continue
				v.gate = minf(v.end,maxf(v.at+.25,beat+RELEASE/beat_len))
				v.released = true
			"pedal":
				if fresh and value >= .5 and not v.released:
					v.caught = true
					v.gate = v.end
				elif value < .5 and v.caught:
					v.gate = minf(v.end,beat+RELEASE/beat_len)
					v.released = true
				else:
					continue
			"vibrato","breath","bow","pressure","energy":
				v.value = value
			_:
				continue
		changed = true
	return changed

func end_breath(cue_id: String, beat: float, beat_len: float) -> bool:
	for v: Dictionary in active.values():
		if v.cue==cue_id and v.kind=="breath" and beat>=v.at and beat<v.gate:
			v.gate = minf(v.end,maxf(v.at+.25,beat+.055/beat_len))
			return true
	return false

func advance(beat: float, beat_len: float) -> void:
	for id: String in active.keys():
		var v: Dictionary = active[id]
		if beat >= v.gate:
			_free_group(id)
		else:
			_mix(v,beat,beat_len)

func _mix(v: Dictionary, beat: float, beat_len: float) -> void:
	var color := clampf(.5+.42*float(v.shape),.04,.96)
	var gain := 1.0
	var age := maxf(0,beat-v.at)*beat_len
	var elapsed := maxf(0,beat-v.updated)*beat_len
	v.smooth = lerpf(v.smooth,v.value,1-exp(-elapsed/.04))
	v.updated = beat
	match v.kind:
		"breath","bow","pressure","energy":
			color = clampf(color+v.smooth*.48,.02,.99)
			gain = db_to_linear(lerpf(-6,3,color))
			if v.kind=="pressure":
				gain *= lerpf(1,.32,clampf((beat-v.end+1)/1.0,0,1))
			if v.kind=="bow":
				gain *= lerpf(.30,1,clampf((beat-v.at)/1.0,0,1))
		"vibrato":
			var depth := clampf(maxf(0,v.shape)*.18+float(v.smooth),0,1)
			for p: AudioStreamPlayer in v.players:
				p.pitch_scale = pow(2,sin(age*TAU*5.4)*depth*.25/12)
		"first","last":
			var emphasis := float(v.shape) if v.kind=="last" else -float(v.shape)
			gain = db_to_linear(emphasis*4+float(v.accent_db))
	if v.kind=="shared":
		color = clampf(.5+float(v.shape)*.48,0,1)
	var envelope := clampf((v.gate-beat)*beat_len/RELEASE,0,1)
	for i in 2:
		var weight := color if i==1 else 1-color
		v.players[i].volume_db = linear_to_db(maxf(.00001,.66*gain*envelope*weight))

func pause_voices(paused: bool) -> void:
	for v: Dictionary in active.values():
		for p: AudioStreamPlayer in v.players:
			p.stream_paused = paused

func _free_group(id: String) -> void:
	for p: AudioStreamPlayer in active[id].players:
		p.stop()
		p.stream_paused = false
		pool.append(p)
	active.erase(id)

func stop() -> void:
	for id: String in active.keys():
		_free_group(id)
