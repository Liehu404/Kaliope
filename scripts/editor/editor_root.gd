extends Control
## 标谱器独立场景的入口。命令行用：
##   Godot --path . res://scenes/editor.tscn
## 不带参数时打开最近导入的歌。
##
## 真正的编辑器逻辑在 scripts/editor/song_editor.gd（SongEditor 节点）。
## 这里只是把 SongEditor 放进树里，并处理"没有歌"的情况。

const SongEditor := preload("res://scripts/editor/song_editor.gd")

var editor: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var songs := SongLibrary.list()
	if songs.is_empty():
		return
	$EmptyLibrary.hide()
	_open(str(songs[0]["id"]))


func _open(id: String) -> void:
	if editor != null:
		editor.queue_free()
	editor = SongEditor.new()
	add_child(editor)
	editor.setup(id)
