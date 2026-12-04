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
		_show_empty()
		return
	_open(str(songs[0]["id"]))


func _open(id: String) -> void:
	if editor != null:
		editor.queue_free()
	editor = SongEditor.new()
	add_child(editor)
	editor.setup(id)


func _show_empty() -> void:
	var bg := ColorRect.new()
	bg.color = G.INK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var msg := Label.new()
	msg.text = "还没有导入的歌曲\n回到主场景点「导入歌曲」"
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.add_theme_font_override("font", G.font("cn"))
	msg.add_theme_font_size_override("font_size", 34)
	msg.add_theme_color_override("font_color", G.PAPER)
	bg.add_child(msg)
	msg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
