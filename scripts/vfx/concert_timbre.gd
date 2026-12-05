class_name ConcertTimbre
extends RefCounted
## Vector components are low-band body, upper-band brightness, and sustain.

const UNKNOWN := Vector3(-1.0, -1.0, -1.0)
const SAMPLES := preload("res://data/live_timbre.json")
const DEFAULTS := {
	"guitar": Vector3(0.56, 0.46, 0.49), "bass": Vector3(0.89, 0.14, 0.69),
	"keys": Vector3(0.45, 0.34, 0.62), "drummer": Vector3(0.31, 0.73, 0.21),
}
const DRUMS := {
	"kick": Vector3(0.96, 0.11, 0.19), "snare": Vector3(0.37, 0.61, 0.23),
	"hat": Vector3(0.10, 0.89, 0.14), "crash": Vector3(0.12, 0.90, 0.53),
}


static func sample(part: String) -> Vector3:
	var row: Array = SAMPLES.data.get(part, [])
	if row.size() != 3:
		return UNKNOWN
	return Vector3(float(row[0]), float(row[1]), float(row[2]))


static func fallback(role: String, articulation: String = "") -> Vector3:
	if role == "drummer" and DRUMS.has(articulation):
		return DRUMS[articulation]
	return DEFAULTS[role]


static func imported(stream: AudioStreamWAV) -> Vector3:
	if stream == null or stream.format != AudioStreamWAV.FORMAT_16_BITS:
		return UNKNOWN
	var pcm := stream.data
	var channels := 2 if stream.stereo else 1
	var stride := maxf(1.0, float(stream.mix_rate) / 8000.0)
	var low := 0.0
	var mid := 0.0
	var total := 0.0
	var bass := 0.0
	var high := 0.0
	var attack := 0.0
	var tail := 0.0
	for i in 2880:
		var at := int(i * stride) * channels * 2
		if at + channels * 2 > pcm.size():
			break
		var value := float(pcm.decode_s16(at))
		if stream.stereo:
			value = (value + pcm.decode_s16(at + 2)) * 0.5
		low += (value - low) * 0.15
		mid += (value - mid) * 0.63
		var energy := value * value
		if i < 1920:
			total += energy
			bass += low * low
			high += (value - mid) * (value - mid)
		if i < 960:
			attack += energy
		else:
			tail += energy
	if total < 1.0:
		return UNKNOWN
	return Vector3(minf(1.0, sqrt(bass / total)), minf(1.0, sqrt(high / total) * 2.6),
		minf(1.0, sqrt(tail / maxf(1.0, attack * 2.0))))
