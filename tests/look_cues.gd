extends SceneTree
## 画风编排回归。需要渲染，不能加 --headless：
##   godot --path . --fixed-fps 30 --script res://tests/look_cues.gd
## 快进歌曲时钟，检查每个转折小节切到了 data/look_cues.json 指定的画风，
## 转场开始后旧画风在三拍内隐藏，并且任一时刻最多两层画风可见。
## 设置环境变量 LOOK_SHOTS=/some/dir 会在每个转折点和转场中途保存截图。
var failures: Array[String] = []

func check(ok: bool, message: String) -> void:
	if not ok and not failures.has(message):
		failures.append(message)

# 不写 Stage 类型：测试脚本编译时自动加载还没注册，引用类型会提前编译 stage.gd。
func visible_looks(stage) -> Array:
	var names := []
	for key: String in stage._looks:
		if stage._looks[key].visible:
			names.append(key)
	return names

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	change_scene_to_file("res://scenes/main.tscn")
	await scene_changed
	var main = current_scene
	var clock = root.get_node("Clock")
	var cues: Dictionary = load("res://data/look_cues.json").data
	var shots := OS.get_environment("LOOK_SHOTS")
	check(main.stage.look == cues.title and visible_looks(main.stage) == [cues.title], "Title look wrong")
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)
	main._start()
	var seen := {}
	var switches := 0
	var last_look: String = main.stage.look
	var cue_bars := {}
	var cue_changes := 0
	var prev_cue := String(cues.title)
	for entry: Dictionary in cues.bars:
		cue_bars[int(entry.bar)] = entry.look
		if entry.look != prev_cue:
			cue_changes += 1
			prev_cue = entry.look
	var transition_frames := 0
	for frame in 7100:
		if main.performance == null:
			break
		clock._bed.stop()
		var bar: int = clock.bar
		if cue_bars.has(bar):
			seen[bar] = true
			if main.stage.look != cue_bars[bar]:
				check(false, "Bar %d expected %s got %s" % [bar, cue_bars[bar], main.stage.look])
		var shown := visible_looks(main.stage)
		check(shown.size() <= 2 and shown.has(main.stage.look), "Layer visibility broke at bar %d" % bar)
		if main.stage.look != last_look:
			switches += 1
			transition_frames = 0
			last_look = main.stage.look
		if shown.size() == 2:
			transition_frames += 1
			if transition_frames == 40 and shots != "":
				root.get_texture().get_image().save_png("%s/transition_bar%02d_%s.png" % [shots, bar, main.stage.look])
		elif transition_frames > 0:
			# 3 拍 = 3 * 60/112 秒，固定 30 fps 下约 48 帧，留出余量。
			check(transition_frames <= 60, "Transition left the old look visible too long")
			transition_frames = 0
		if shots != "" and cue_bars.has(bar) and shown.size() == 1 and not seen.has(-bar):
			seen[-bar] = true
		await process_frame
	check(seen.size() >= cue_bars.size(), "Not every cue bar was reached")
	check(switches == cue_changes, "Look switches %d, cue table has %d" % [switches, cue_changes])
	check(switches <= 6, "Looks switch too often: %d" % switches)
	check(main.rig.shots_played >= 40, "Camera moved too little: %d shots" % main.rig.shots_played)
	print("cue bars reached: ", cue_bars.size(), " switches: ", switches, " camera shots: ", main.rig.shots_played)
	# 与 main.gd 里 Esc 的处理一致：先结束演奏，再回标题。
	main._end_play()
	main._title()
	# 回标题同样是一次液化转场，等它走完再查可见层。
	for frame in 90:
		await process_frame
	check(main.stage.look == cues.title and visible_looks(main.stage) == [cues.title], "Quit did not restore the title look")
	print("Look cues: ", failures)
	quit(0 if failures.is_empty() else 1)
