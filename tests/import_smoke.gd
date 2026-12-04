extends SceneTree
## 无头验证：导入一段 wav → 分析 → 写入 user:// → 再读回来。

func _init() -> void:
	var src := "res://audio/bed.ogg"
	# 用项目里现成的音频做导入源；ogg 没有 PCM，用来验证"时长 + 空谱面"路径
	var r := SongImport.import_file(ProjectSettings.globalize_path(src), "smoke", "test")
	print("import:", r.get("ok"), " id=", r.get("id"), " err=", r.get("error", ""))
	if r.get("ok", false):
		var id: String = r["id"]
		var chart := SongLibrary.load_chart(id)
		print("chart bpm=", chart.get("bpm"), " length=", roundf(float(chart.get("length", 0.0)) * 100.0) / 100.0,
			" lanes=", [chart["lanes"][0].size(), chart["lanes"][1].size(), chart["lanes"][2].size()],
			" audio=", SongLibrary.audio_path(id) != "")
		print("listed:", SongLibrary.list().size())
		SongLibrary.delete(id)
		print("after delete:", SongLibrary.list().size())
	quit()
