extends RefCounted
## One authored lane owns a series of takes. Gesture offsets and gates are in beats.
var spec: Dictionary
var tape: Array = []
var draft: Array = []
var recording := false
var take_index := -1
var take_start := -INF
var _previous := -INF
var ended := false

func _init(window: Dictionary) -> void:
	spec = window

func _begin_take() -> void:
	take_index += 1
	take_start = spec.takes[take_index]
	recording = true
	draft = []

func record(at: float, target: float, strength: float, max_beats: float) -> Dictionary:
	if not recording and take_index+1 < spec.takes.size() and target == float(spec.takes[take_index+1]):
		_begin_take()
	if not recording:
		return {}
	var phase := clampf(at-take_start,0,spec.period-.12)
	phase = lerpf(phase, snappedf(phase,.25),.28)
	var entry := {"phase":phase,"strength":strength,"length":minf(max_beats,spec.period-phase)}
	draft.append(entry)
	return entry

func advance(beat: float, band: Node) -> void:
	if ended or beat < float(spec.takes[0]):
		return
	if beat >= float(spec.end):
		ended = true
		tape.clear()
		draft.clear()
		recording = false
		band.end_replays()
		return
	if take_index+1 < spec.takes.size() and beat >= float(spec.takes[take_index+1]):
		_begin_take()
	if recording and beat >= take_start+float(spec.period):
		if not draft.is_empty():
			tape = draft
		draft = []
		recording = false
	if not tape.is_empty():
		# All authored replacements start on a period boundary. Anchor each
		# playback to the first take so a completely missed replacement is silent
		# in the draft and leaves the previous performance on the original grid.
		var origin := float(spec.takes[0])
		var period := float(spec.period)
		for entry: Dictionary in tape:
			var cycle := floorf((beat-origin-float(entry.phase))/period)
			var onset := origin+cycle*period+float(entry.phase)
			if onset <= _previous or onset > beat or beat-onset > .45:
				continue
			var bar := floori(onset/4)+1
			var part := "%s_chord_%s" % [spec.role, Clock.chord_at(bar)]
			var length := minf(entry.length,spec.end-onset)
			band.sound(part,length*Clock.beat_len,float(entry.strength)*(.50 if recording else .76),
				"loop",(beat-onset)*Clock.beat_len)
	_previous = beat
