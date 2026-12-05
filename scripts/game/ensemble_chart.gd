extends RefCounted
## Compile the authored arrangement against stable (seat, beat, part) identities.
const SCORE := preload("res://data/ensemble_score.json")
const LIVE := preload("res://data/live_score.json")
const SEATS := {
	"drums": ["架子鼓", "底鼓", "军鼓", "嗵鼓", "镲"],
	"guitar": ["电吉他", "低拨", "回拨", "和弦", "高拨"],
	"keys": ["电钢琴", "低区", "内声", "和弦", "高区"],
	"bass": ["贝斯", "根音", "经过", "五度", "高音"],
	"harp": ["竖琴", "低弦", "中低", "中高", "高弦"],
	"chords": ["手风琴", "低位", "推", "拉", "高位"],
	"wind": ["管乐", "低音", "中低", "中高", "高音"],
	"marimba": ["木琴", "低片", "中低", "中高", "高片"],
	"bow": ["弓弦", "低位", "中低", "中高", "高位"],
	"shaker": ["沙锤", "去", "回", "轻摇", "重摇"],
}
const CONTROLS := {"choke":"收镲", "damp":"止弦", "pedal":"延音踏板", "vibrato":"揉弦",
	"pressure":"风箱气压", "bow":"弓速", "breath":"气声", "energy":"摇动能量", "shared":"收拢琴弦",
	"first":"双槌重音", "last":"高音重音", "attack":"音头轻重"}
var cues: Array[Dictionary] = []
var ordinary: Array[Dictionary] = []
var tasks: Array[Dictionary] = []
var groups: Array[Dictionary] = []
var attacks: Array[Dictionary] = []
var errors: Array[String] = []

static func seat_at(beat: float, player: int) -> String:
	var result: String = SCORE.data.routes[0][player+1]
	for row: Array in SCORE.data.routes:
		if (float(row[0])-1)*4 > beat:
			break
		result = row[player+1]
	return result

static func next_seat(beat: float, player: int) -> Array:
	var seat := seat_at(beat, player)
	for row: Array in SCORE.data.routes:
		var start := (float(row[0])-1)*4
		if start > beat and row[player+1] != seat:
			return [start, row[player+1]]
	return []

static func in_rest(beat: float) -> bool:
	for rest: Array in SCORE.data.rests:
		if beat >= rest[0] and beat < rest[1]:
			return true
	return false

static func mask(token: String) -> int:
	var result := 0
	for letter in token:
		result |= 1 << "FGHJ".find(letter)
	return result

static func identity(seat: String, beat: float, part: String) -> String:
	return "%s@%d/%s" % [seat, roundi(beat*480), part]

func _init() -> void:
	var replaced := {}
	for row: Dictionary in SCORE.data.cues:
		var spec: Dictionary = SCORE.data.phrases[row.phrase]
		var cue := {"id":identity(spec.seat,row.beat,row.phrase), "phrase":row.phrase,
			"seat":spec.seat, "at":float(row.beat), "open":row.beat-SCORE.data.preparation,
			"close":row.beat-SCORE.data.cutoff, "end":float(row.beat), "title":spec.title,
			"gesture":spec.gesture, "partner":row.get("partner",""), "special":true}
		var actions: Array = []
		for token: String in spec.gesture:
			actions.append(mask(token))
		cue.masks = actions
		cue.controls = []
		for pair: Array in row.replace:
			var key := identity(spec.seat,pair[0],pair[1])
			if replaced.has(key):
				errors.append("Duplicate replacement "+key)
			replaced[key] = 0
		for i in spec.groups.size():
			var g: Dictionary = spec.groups[i]
			if not g.control in cue.controls:
				cue.controls.append(g.control)
			var first := float(g.notes[0][0]) + float(row.beat)
			var end := first
			for j in g.notes.size():
				var note: Array = g.notes[j]
				end = maxf(end, row.beat+note[0]+note[2])
				attacks.append({"at":row.beat+note[0], "cue":cue.id, "seat":spec.seat,
					"id":"%s/%d/%d"%[cue.id,i,j], "velocity":note[3], "pitch":note[1]})
			groups.append({"at":first, "end":end, "cue":cue.id, "control":g.control,
				"stem":"%s_%d"%[row.phrase,i], "id":"%s/%d"%[cue.id,i]})
			cue.end = maxf(cue.end,end)
		cues.append(cue)
		tasks.append(cue)
	for track: Dictionary in LIVE.data.tracks:
		for event: Dictionary in track.events:
			var key := identity(track.id,event.beat,event.part)
			if replaced.has(key):
				replaced[key] += 1
				continue
			if in_rest(event.beat):
				continue
			var row := {"id":key, "seat":track.id, "at":float(event.beat), "part":event.part,
				"duration":event.length, "end":event.beat+event.length, "special":false,
				"open":event.beat-.3, "close":event.beat+.3, "mask":_ordinary_mask(track.id,event),
				"hold":float(event.length)>=1.3 and track.id not in ["drums","marimba","shaker"],
				"backing":_hands_busy(track.id,event.beat, event.length)}
			ordinary.append(row)
			if not row.backing:
				tasks.append(row)
	for key: String in replaced:
		if replaced[key] != 1:
			errors.append("Replacement matches %s events: %s"%[replaced[key],key])
	for rows: Array in [ordinary,tasks,groups,attacks]:
		rows.sort_custom(func(a,b): return a.at < b.at if a.at != b.at else a.id < b.id)

func _hands_busy(seat: String, at: float, duration: float) -> bool:
	for cue in cues:
		if seat in [cue.seat,cue.partner] and at+minf(duration,1.5)+.3 > cue.open and at-.3 < cue.end:
			return true
	return false

static func drum_map(at: float) -> Array:
	var mapping: Array = SCORE.data.drum_maps[0][1]
	for row: Array in SCORE.data.drum_maps:
		if (row[0]-1)*4>at:
			break
		mapping = row[1]
	return mapping

static func lane_labels(seat: String, beat: float) -> Array:
	if seat!="drums":
		return SEATS[seat].slice(1)
	var labels := {"kit_kick":"底鼓","kit_snare":"军鼓","kit_tom":"嗵鼓","kit_crash":"镲"}
	var result := []
	for part: String in drum_map(beat):
		result.append(labels[part])
	return result

static func _ordinary_mask(seat: String, event: Dictionary) -> int:
	var part: String = event.part
	var tail := part.get_slice("_",part.count("_"))
	if seat == "drums":
		var mapping := drum_map(event.beat)
		if part=="drums_fill":
			return (1<<mapping.find("kit_snare"))|(1<<mapping.find("kit_tom"))
		return 1<<mapping.find(part)
	if "_note_" in part:
		var pitch := tail.to_int()
		var low := 29 if seat=="bass" else (53 if seat=="bow" else 65)
		var step := 4.0 if seat=="bass" else 5.0
		return 1 << clampi(floori((pitch-low)/step),0,3)
	if seat == "shaker":
		return 1 << posmod(floori(event.beat*2),4)
	if seat == "harp" and tail.is_valid_int():
		return 1 << clampi(tail.to_int(),0,3)
	if "_chord_" in part or part.begins_with("acc_"):
		return {"Am":3,"C":6,"G":12,"F":5,"Dm":10}.get(tail,3)
	return 1 << posmod(floori(event.beat*2),4)
