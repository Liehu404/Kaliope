class_name SongImport
extends RefCounted
## 把用户选的音频文件变成一首可玩的歌。
##
## 流程：选文件 → 读时长 → 复制到 user://songs/<id>/audio.<ext>
##       → 分析（SongAnalyze）生成建议谱面 → 写入 meta.json + chart.json
##
## Godot 能直接播放 wav / ogg。mp3 在 4.x 里 AudioStreamMP3 也能读，
## 但为了统一，mp3 会先转成 wav 再存（见 _transcode_to_wav）。

signal progress(text: String)
signal imported(id: String)


static func import_file(src_path: String, title: String = "", artist: String = "") -> Dictionary:
	## 同步导入，返回 {ok, id, error}
	var native := src_path if not src_path.begins_with("user://") else ProjectSettings.globalize_path(src_path)
	if native == "" or not FileAccess.file_exists(native):
		return {"ok": false, "error": "找不到文件：%s" % src_path}

	var ext := src_path.get_extension().to_lower()
	if not ["wav", "ogg", "mp3"].has(ext):
		return {"ok": false, "error": "不支持的格式 .%s（用 wav / ogg / mp3）" % ext}

	var display := title if title != "" else src_path.get_file().get_basename()
	var id := SongLibrary.make_id(display)
	var base := SongLibrary.path_of(id)
	var mk := DirAccess.make_dir_recursive_absolute(base)
	if mk != OK:
		return {"ok": false, "error": "无法创建歌曲目录 %s（%d）" % [base, mk]}

	# 1. 拷贝音频。wav / ogg / mp3 三种 Godot 都能直接用对应的 stream 读，
	#    所以不需要转码：原样拷贝，读取时按扩展名选解码器。
	var stored := "%s/audio.%s" % [base, ext]
	var err := DirAccess.copy_absolute(native, ProjectSettings.globalize_path(stored))
	if err != OK:
		return {"ok": false, "error": "无法写入歌曲目录（%d）" % err}

	# 2. 读时长
	var stream := load_audio(stored)
	var length := 0.0
	if stream is AudioStream:
		length = stream.get_length()
	if length <= 0.0:
		length = SongAnalyze.probe_length_pcm(stored)

	# 3. 分析出建议谱面。ogg / mp3 没有可读 PCM，分析给不出节奏，谱面留给标谱器；
	#    BPM 由后台分轨脚本给出（它在 Python 里能直接解码任意格式），见 SongSeparate。
	var analyze := SongAnalyze.new()
	var result: Dictionary = analyze.build(stored)
	var chart: Dictionary = result.get("chart", SongLibrary.empty_chart(120.0))
	var chart_len := float(chart.get("length", 0.0))
	chart["length"] = length if length > 0.0 else chart_len
	chart["auto"] = bool(result.get("ok", false))
	length = float(chart["length"])

	# 4. 写元数据
	SongLibrary.write_json("%s/meta.json" % base, {
		"title": display,
		"artist": artist,
		"bpm": float(chart["bpm"]),
		"length": length,
		"source": native.get_file(),
		"imported_at": Time.get_datetime_string_from_system(),
	})
	SongLibrary.save_chart(id, chart)
	return {"ok": true, "id": id, "chart": chart, "length": length, "auto": chart["auto"]}


static func load_audio(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"wav":
			return AudioStreamWAV.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
		"mp3":
			return AudioStreamMP3.load_from_file(path)
	return null


## 供 UI 调用：弹文件选择框，选好后走 import_file。
static func choose_and_import(owner: Node, on_done: Callable) -> void:
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.use_native_dialog = false
	dlg.title = "选择要导入的歌曲"
	dlg.add_filter("*.wav,*.ogg,*.mp3", "音频文件")
	dlg.size = Vector2i(900, 600)
	var title_edit := LineEdit.new()
	title_edit.placeholder_text = "歌曲名（留空则用文件名）"
	title_edit.custom_minimum_size = Vector2(0, 40)
	var artist_edit := LineEdit.new()
	artist_edit.placeholder_text = "艺术家（可选）"
	artist_edit.custom_minimum_size = Vector2(0, 40)
	var box := VBoxContainer.new()
	box.add_child(title_edit)
	box.add_child(artist_edit)
	dlg.add_child(box)
	dlg.file_selected.connect(func(path: String):
		var r := import_file(path, title_edit.text.strip_edges(), artist_edit.text.strip_edges())
		on_done.call(r)
		dlg.queue_free()
	)
	owner.add_child(dlg)
	dlg.popup_centered_ratio(0.75)
