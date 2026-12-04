class_name SongSeparate
extends RefCounted
## 后台分离：导入后调用本机 Python + demucs 把歌曲拆成 鼓 / 贝斯 / 其他。
##
## 游戏里不内置推理引擎（见 README）：Godot 端只负责把 tools/separate_song.py
## 拉起来，并轮询 user://songs/<id>/stems/progress 拿进度。分离完成后写入
## stems/info.json 和三轨 wav，标谱器据此按轨试听。
##
## 解释器查找顺序：
##   1. G.separate_python（设置里填的路径）
##   2. 本机 keliPo venv（已验证装有 demucs）
##   3. PATH 上的 python / python3

const SCRIPT := "res://tools/separate_song.py"
const LOCK := "busy"          # 有分离在跑时存在

## 正在跑的进程：song_id -> pid
static var _running := {}


## 是否已有分离结果
static func is_done(id: String) -> bool:
	return SongLibrary.has_stems(id)


## 分离进度：{state: "idle"|"running"|"done"|"failed"|"noenv", pct: int, note: String}
static func status(id: String) -> Dictionary:
	var stems := SongLibrary.stems_dir(id)
	if SongLibrary._exists("%s/info.json" % stems):
		return {"state": "done", "pct": 100, "note": "已分离"}
	var prog: Variant = SongLibrary.read_json("%s/progress" % stems, {})
	if _running.has(id):
		var pct := int(prog.get("pct", 0)) if prog is Dictionary else 0
		return {"state": "running" if pct >= 0 else "failed", "pct": maxi(0, pct),
				"note": str(prog.get("note", "")) if prog is Dictionary else ""}
	if not has_environment():
		return {"state": "noenv", "pct": 0, "note": "没有找到可用的 Python + demucs"}
	if prog is Dictionary and int(prog.get("pct", 0)) < 0:
		return {"state": "failed", "pct": 0, "note": str(prog.get("note", "分离失败"))}
	return {"state": "idle", "pct": 0, "note": "未分离"}


## 启动后台分离；已经做过或正在跑时直接返回。
## 由游戏带着一个独立 headless Godot 进程（background/separate_job.gd）去跑，
## 这样外部 python 的工作目录是项目根，而不是 .godot 导入缓存目录。
static func start_async(id: String) -> bool:
	return launch(id)


static func launch(id: String) -> bool:
	if id == "" or is_done(id) or _running.has(id):
		return false
	if SongLibrary.audio_path(id) == "":
		return false
	if find_python().is_empty():
		SongLibrary.write_json("%s/progress" % SongLibrary.stems_dir(id),
			{"pct": -1, "note": "没有找到 Python；在标谱器里设置解释器路径"})
		return false
	var exe := OS.get_executable_path()
	var project := ProjectSettings.globalize_path("res://")
	var args := PackedStringArray(["--headless", "--path", project,
		"--script", "res://background/separate_job.gd", "--", "entry=" + id])
	var pid := OS.create_process(exe, args, false)
	if pid <= 0:
		push_error("[SongSeparate] 启动后台分离进程失败")
		return false
	_running[id] = pid
	return true


## 由 background/separate_job.gd 在后台进程里调用：真正去跑 python。
## 纯同步，阻塞的是后台进程，不阻塞游戏。
static func run(id: String) -> void:
	var py := find_python()
	if py.is_empty():
		return
	var progress := "%s/progress" % SongLibrary.stems_dir(id)
	SongLibrary.write_json(progress, {"pct": 0, "note": "启动"})
	var args := PackedStringArray([
		ProjectSettings.globalize_path("res://tools/separate_song.py"),
		"--audio", ProjectSettings.globalize_path(SongLibrary.audio_path(id)),
		"--out", ProjectSettings.globalize_path(SongLibrary.path_of(id)),
	])
	var out: Array = []
	var code := OS.execute(py, args, out, false)
	if code != 0:
		# 脚本自己会写失败原因；进程异常退出时补一条
		var cur: Variant = SongLibrary.read_json(progress, {})
		if not (cur is Dictionary and int(cur.get("pct", 0)) < 0):
			SongLibrary.write_json(progress, {"pct": -1, "note": "分离进程退出码 %d" % code})


## 从命令行取一个待分离的歌（没有则返回 ""）
static func begin() -> String:
	for s in SongLibrary.list():
		var id := str(s.get("id", ""))
		if id != "" and not is_done(id):
			return id
	return ""


## 每帧/定时调用：把已经退出的进程从表里清掉。返回是否仍在跑。
static func poll(id: String) -> bool:
	if not _running.has(id):
		return false
	var pid: int = _running[id]
	if OS.is_process_running(pid):
		return true
	_running.erase(id)
	return false


static func is_running(id: String) -> bool:
	poll(id)
	return _running.has(id)


## 找到解释器路径，找不到返回 ""。
static func find_python() -> String:
	var g := _g()
	var configured := str(g.get("separate_python")) if g != null else ""
	if configured != "" and FileAccess.file_exists(configured):
		return configured
	var home := OS.get_environment("USERPROFILE") if OS.get_name() == "Windows" else OS.get_environment("HOME")
	if home != "":
		for rel in [
			".keliPo-venv/venv/Scripts/python.exe",
			".keliPo-venv/venv/bin/python",
		]:
			var p := "%s/%s" % [home, rel]
			if FileAccess.file_exists(p):
				return p
	for name in ["python3", "python", "py"]:
		var found := _find_in_path(name)
		if found != "":
			return found
	return ""


## PATH 上找可执行文件
static func _find_in_path(name: String) -> String:
	var dirs := OS.get_environment("PATH").split(";") if OS.get_name() == "Windows" else OS.get_environment("PATH").split(":")
	var exts := PackedStringArray([""])
	if OS.get_name() == "Windows":
		exts = PackedStringArray(["", ".exe", ".bat"])
	for d in dirs:
		if d == "":
			continue
		for e in exts:
			var p := d.path_join(name + e)
			if FileAccess.file_exists(p):
				return p
	return ""


## 解释器存在 + 能 import demucs。首次调用会慢一点（启动一次 python）。
static var _env_cache := {}

static func has_environment() -> String:
	var py := find_python()
	if py.is_empty():
		return ""
	if _env_cache.has(py):
		return py if _env_cache[py] else ""
	# python -c 大约 0.3–1 秒，缓存结果，只在第一次或改设置后付这个代价
	var out: Array = []
	var ok := OS.execute(py, PackedStringArray(["-c", "import demucs, soundfile"]), out, false) == 0
	_env_cache[py] = ok
	return py if ok else ""


## 用户手动指定解释器后写回设置
static func set_python(path: String) -> void:
	var g := _g()
	if g != null:
		g.set("separate_python", path)
		g.call("save_settings")
	_env_cache.clear()


## 按名字取 G 单例：运行时是 autoload，测试/后台进程里没有就返回 null
static func _g() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.root.get_node_or_null("G")
