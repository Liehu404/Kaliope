class_name LookDirector
extends Node
## 按歌曲进程编排画风。内置曲目读取 data/look_cues.json 的小节表，
## 导入模式沿用它按歌曲进度推算的段落。

signal cue(look: String, seconds: float)

const CUES := preload("res://data/look_cues.json")

var active := false
var _last := ""


func _ready() -> void:
	Clock.bar_started.connect(_on_bar)


func begin() -> void:
	active = true
	_last = ""
	_send(look_for(1))


func end() -> void:
	active = false


func look_for(bar: int) -> String:
	if Clock.song.has("sections"):
		var chosen := ""
		for entry: Dictionary in CUES.data.bars:
			if int(entry.bar) > bar:
				break
			chosen = entry.look
		return chosen
	return CUES.data.title


func external_phase(phase: String, section_seconds: float) -> void:
	if active:
		_send(CUES.data.external_looks.get(phase, CUES.data.title), minf(Clock.beat_len * 3.0, section_seconds * 0.72))


func _on_bar(bar: int) -> void:
	if active and Clock.song.has("sections"):
		_send(look_for(bar))


func _send(look: String, seconds := -1.0) -> void:
	if look != "" and look != _last:
		_last = look
		cue.emit(look, seconds)
