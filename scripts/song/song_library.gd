class_name SongLibrary
extends RefCounted
## 导入歌曲的存放与读取。
##
## 每首歌是一个目录：user://songs/<id>/
##   audio.<ext>   原音频（wav / ogg / mp3，按扩展名直接解码）
##   meta.json     标题、艺术家、bpm、时长
##   chart.json    谱面：{"lanes": [[{t,dur,type}], ...], "bpm", "length",
##                          "detected": {...}, "grid": "1/8"}
##   stems/        demucs 分离结果：drums.wav / bass.wav / other.wav + info.json
##
## 内置歌曲（res://data/song.json + res://audio/bed.ogg）不在这里，由 Clock 直接加载。

const ROOT := "user://songs"
## 随仓库分发的已标定歌曲（res://charted_songs/<id>/）。首次启动时复制到 user://songs，
## 这样别人拉下仓库就能直接玩到这些手工标好的歌。
const BUNDLED := "res://charted_songs"
const LANE_NAMES := ["鼓", "吉他", "钢琴"]
const LANE_COLORS := [Color("FF6A2B"), Color("2F6BFF"), Color("B25CFF")]


static func ensure_root() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT)
	_sync_bundled()


## 把仓库自带的 charted_songs/* 复制进 user://songs（已存在的不动）。
static func _sync_bundled() -> void:
	if not DirAccess.dir_exists_absolute(BUNDLED):
		return
	var src := DirAccess.open(BUNDLED)
	if src == null:
		return
	src.list_dir_begin()
	var name := src.get_next()
	while name != "":
		if src.current_is_dir() and not name.begins_with("."):
			var dst := "%s/%s" % [ROOT, name]
			if not DirAccess.dir_exists_absolute(dst):
				_copy_dir("%s/%s" % [BUNDLED, name], dst)
		name = src.get_next()
	src.list_dir_end()


static func _copy_dir(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		var sp := "%s/%s" % [from, n]
		var tp := "%s/%s" % [to, n]
		if d.current_is_dir():
			_copy_dir(sp, tp)
		else:
			var data := FileAccess.get_file_as_bytes(sp)
			if data.size() > 0:
				var f := FileAccess.open(tp, FileAccess.WRITE)
				if f != null:
					f.store_buffer(data)
					f.close()
		n = d.get_next()
	d.list_dir_end()


static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	ensure_root()
	var dir := DirAccess.open(ROOT)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if dir.current_is_dir() and not name.begins_with("."):
			# 只有目录里有音频才算一首歌，避免失败导入留下的空目录变成幽灵条目
			if audio_path(name) != "":
				var meta: Dictionary = read_json("%s/%s/meta.json" % [ROOT, name], {})
				meta["id"] = name
				out.append(meta)
		name = dir.get_next()
	dir.list_dir_end()
	out.sort_custom(func(a, b): return str(a.get("title", a["id"])) < str(b.get("title", b["id"])))
	return out


static func path_of(id: String) -> String:
	return "%s/%s" % [ROOT, id]


static func audio_path(id: String) -> String:
	var base := path_of(id)
	for ext in ["wav", "ogg", "mp3"]:
		if _exists("%s/audio.%s" % [base, ext]):
			return "%s/audio.%s" % [base, ext]
	return ""


## user:// 是虚拟路径，FileAccess.file_exists 对它不可靠；统一走 DirAccess。
static func _exists(path: String) -> bool:
	if path.begins_with("res://"):
		return FileAccess.file_exists(path)
	var dir := DirAccess.open(path.get_base_dir())
	if dir == null:
		return false
	return dir.file_exists(path.get_file())


static func read_json(path: String, fallback: Variant) -> Variant:
	if not _exists(path):
		return fallback
	var txt := FileAccess.get_file_as_string(path)
	var j: Variant = JSON.parse_string(txt) if txt != "" else null
	return j if j != null else fallback


static func write_json(path: String, data: Variant) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return OK


static func load_chart(id: String) -> Dictionary:
	var base := path_of(id)
	var meta: Dictionary = read_json("%s/meta.json" % base, {})
	var chart: Dictionary = read_json("%s/chart.json" % base, {})
	if chart.is_empty():
		chart = empty_chart(float(meta.get("bpm", 120.0)))
	chart["bpm"] = float(chart.get("bpm", meta.get("bpm", 120.0)))
	chart["length"] = float(chart.get("length", meta.get("length", 0.0)))
	chart["title"] = str(meta.get("title", id))
	chart["artist"] = str(meta.get("artist", ""))
	chart["id"] = id
	return chart


static func save_chart(id: String, chart: Dictionary) -> Error:
	# 写全谱面字段（lanes / detected / grid / stem ...），但去掉只属于运行时的键
	var data: Dictionary = chart.duplicate(true)
	data.erase("title")
	data.erase("artist")
	data.erase("id")
	data["bpm"] = float(chart.get("bpm", 120.0))
	data["length"] = float(chart.get("length", 0.0))
	data["lanes"] = chart.get("lanes", [[], [], []])
	return write_json("%s/chart.json" % path_of(id), data)


static func empty_chart(bpm: float) -> Dictionary:
	return {"bpm": bpm, "length": 0.0, "lanes": [[], [], []]}


static func stems_dir(id: String) -> String:
	return "%s/stems" % path_of(id)


## 分轨目录里的某一轨（drums / bass / other），没有返回 ""。
static func stem_path(id: String, part: String) -> String:
	# 优先 ogg（初始化快），老的分轨是 wav 也能用
	for ext in ["ogg", "wav"]:
		var p := "%s/%s.%s" % [stems_dir(id), part, ext]
		if _exists(p):
			return p
	return ""


## 给「挖空」用的 PCM wav：和播放用的 ogg 放在一起，缺失时返回 ""。
static func stem_wav_path(id: String, part: String) -> String:
	var p := "%s/%s.wav" % [stems_dir(id), part]
	return p if _exists(p) else ""


static func has_stems(id: String) -> bool:
	return _exists("%s/info.json" % stems_dir(id))


static func make_id(title: String) -> String:
	## 目录名只用 ASCII 安全字符；中文歌名会变成汉字本身（Godot 支持 UTF-8 路径），
	## 只把路径分隔符和 Windows 保留字符替换掉。
	var safe := ""
	for ch in title:
		if ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
			safe += "_"
		elif ch == " ":
			safe += "_"
		else:
			safe += ch
	safe = safe.strip_edges()
	if safe == "" or safe.replace("_", "") == "":
		safe = "song"
	# Windows 单段路径上限 255 字符；中文按 3 字节算，留足余量
	if safe.to_utf8_buffer().size() > 180:
		safe = safe.to_utf8_buffer().slice(0, 180).get_string_from_utf8()
	if safe == "":
		safe = "song"
	var candidate := safe
	var n := 2
	while DirAccess.dir_exists_absolute("%s/%s" % [ROOT, candidate]):
		candidate = "%s_%d" % [safe, n]
		n += 1
	return candidate


static func delete(id: String) -> void:
	## 递归删除 user://songs/<id>。DirAccess.remove 只删文件，所以先清文件再删目录。
	var base := path_of(id)
	_delete_tree(base)
	DirAccess.remove_absolute(base)


static func _delete_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		var child := path.path_join(f) if path.ends_with("/") else path + "/" + f
		if dir.current_is_dir():
			_delete_tree(child)
			DirAccess.remove_absolute(child)
		else:
			dir.remove(f)
		f = dir.get_next()
	dir.list_dir_end()
