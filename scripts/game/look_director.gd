class_name LookDirector
extends Node
## 按歌曲进程编排画风。内置曲目读取 data/look_cues.json 的小节表，
## 导入的歌没有段落信息，按固定小节数在三种画风间轮换。

signal cue(look: String)

const CUES := preload("res://data/look_cues.json")

var active := false
var _last := ""


func _ready() -> void:
	Clock.bar_started.connect(_on_bar)


func begin() -> void:
	active = true
	_last = ""
	_send(look_for(maxi(1, Clock.bar)))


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
	var cycle: Array = CUES.data.cycle
	return cycle[(maxi(bar - 1, 0) / int(CUES.data.cycle_bars)) % cycle.size()]


func _on_bar(bar: int) -> void:
	if active:
		_send(look_for(bar))


func _send(look: String) -> void:
	if look != "" and look != _last:
		_last = look
		cue.emit(look)
