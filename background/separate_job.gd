extends SceneTree
## entry= 参数：一首歌的 id。在后台进程里跑 demucs 分离。
## 用法：godot --headless --path . --script res://background/separate_job.gd -- entry=<id>
## 这么做是为了让外部 python 的工作目录是项目根，而不是 .godot 导入缓存目录。

func _init() -> void:
	var id := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("entry="):
			id = a.substr("entry=".length())
	# 用关键字等待脚本真正加载完，再拿它的静态方法
	var sep: Variant = load("res://scripts/song/song_separate.gd")
	if sep == null:
		quit(2)
		return
	if id == "":
		id = sep.call("begin")
	if id != "":
		sep.call("run", id)
	quit()
