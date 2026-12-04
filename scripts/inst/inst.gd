class_name Inst
extends Node3D
## 乐器基类：谱面事件 → 目标球，输入 → 判定 → 出声 → 反馈。
## 子类实现 build / target_spec / on_swing / step / bot_do。

const MAX_BALLS := 4

var game: Node
var player: Player
var panel: StagePanel
var slot := ""
var info: Dictionary = {}
var color := Color.WHITE
var approach := 1.0714
var targets: Array[Target] = []
var hand := Vector2.ZERO
var pitched := true
var retired := false
var _evs: Array = []
var _idx := 0
var _bot: Dictionary = {}
var _seen := {}


func setup(g: Node, p: Player, pn: StagePanel, slot_name: String, slot_info: Dictionary, from_bar: int = 1) -> void:
	game = g
	player = p
	panel = pn
	slot = slot_name
	info = slot_info
	color = Notes.slot_color(slot)
	approach = Judge.cfg["approach_beats"] * Clock.beat_len
	_evs = Clock.events(slot)
	_idx = 0
	while _idx < _evs.size() and float(_evs[_idx]["beat"]) < (from_bar - 1) * 4.0:
		_idx += 1
	player.swing.connect(_swing_cb)
	player.btn_changed.connect(_btn_cb)
	player.trig_changed.connect(_trig_cb)
	build()


func retire() -> void:
	retired = true
	if player.swing.is_connected(_swing_cb):
		player.swing.disconnect(_swing_cb)
		player.btn_changed.disconnect(_btn_cb)
		player.trig_changed.disconnect(_trig_cb)
	for t in targets:
		if is_instance_valid(t):
			t.queue_free()
	targets.clear()
	on_retire()


# ---- 子类覆盖 ----
func build() -> void: pass
func on_retire() -> void: pass
func target_spec(_ev: Dictionary) -> Dictionary: return {}
func on_swing(_power: float) -> void: pass
func on_btn(_down: bool) -> void: pass
func on_trig(_down: bool) -> void: pass
func step(_now: float, _dt: float) -> void: pass
func bot_do(_t: Target) -> void: player.fire_swing(randf_range(0.5, 0.9))
func free_sample() -> String: return ""
func sample_for(ev: Dictionary) -> String: return Notes.sample(slot, ev)


func _btn_cb(d: bool) -> void:
	if player.active and not retired:
		on_btn(d)


func _trig_cb(d: bool) -> void:
	if not retired:
		on_trig(d)


func _swing_cb(power: float) -> void:
	if player.active and not retired:
		on_swing(power)


func tick(now: float, dt: float) -> void:
	hand = panel.local_of(player.pos)
	_prune()
	_spawn(now)
	for i in targets.size():
		targets[i].emph = [1.0, 0.7, 0.45, 0.3][mini(i, 3)]
		targets[i].tick(now)
	if player.kind == "bot":
		_bot_step(now, dt)
	step(now, dt)


func _spawn(now: float) -> void:
	while _idx < _evs.size():
		var ev: Dictionary = _evs[_idx]
		var t_hit := Clock.beat_to_time(ev["beat"])
		if t_hit - approach > now or targets.size() >= MAX_BALLS:
			break
		_idx += 1
		if not ev.get("judged", true) or game.was_scored(ev) or t_hit < now - 0.25:
			continue
		var spec := target_spec(ev)
		if spec.is_empty():
			continue
		spec["practice"] = Clock.is_safe(int(ev.get("bar", 0)))
		var t := Target.new()
		add_child(t)
		t.setup(spec, color, t_hit, approach, ev)
		targets.append(t)


func _prune() -> void:
	var keep: Array[Target] = []
	for t in targets:
		if not is_instance_valid(t) or t.is_queued_for_deletion():
			continue
		if t.state == "miss" and not _seen.has(t.get_instance_id()):
			_seen[t.get_instance_id()] = true
			game.report(t.ev, player, 0.0)
		keep.append(t)
	targets = keep


## 离 now 最近、偏差不超过 300 ms 且满足条件的目标。
func nearest(now: float, pred: Callable = Callable()) -> Target:
	var best: Target = null
	var bd: float = float(Judge.cfg["max_ms"]) / 1000.0
	for t in targets:
		if not is_instance_valid(t) or t.is_queued_for_deletion() or t.state != "wait":
			continue
		if pred.is_valid() and not pred.call(t):
			continue
		var d := absf(now - t.t_hit)
		if d <= bd:
			bd = d
			best = t
	return best


func now_t() -> float:
	return Clock.now()


# ---- 共用：判定、出声、反馈 ----
## 命中一个目标：算偏差、出声（早了延后到拍点，晚了立刻出声）、画反馈、记成绩。
func resolve(t: Target, now: float, power: float, sample_name: String, extra_cents: float = 0.0,
		vol_mul: float = 1.0) -> Dictionary:
	var dev := (now - t.t_hit) * 1000.0 - float(G.offset_ms)
	var res := Judge.evaluate(dev, t.practice)
	if res["tier"] == "miss":
		return res
	var at := maxf(now, t.t_hit)
	var vol: float = Judge.power_gain(power) * float(res["vol"]) * vol_mul * game.slot_mix(slot, player)
	if not sample_name.is_empty():
		Sfx.play_at(at, sample_name, Sfx.lin(vol * 0.9), float(res["cents"]) + extra_cents, game.bus_for(player, res["bus"]))
	t.dev_ms = dev
	t.settle(res, now)
	var wp := t.global_position
	game.hit_fx(wp, color, res, power, player)
	game.report(t.ev, player, float(res["quality"]))
	_seen[t.get_instance_id()] = true
	return res


## 没匹配上目标的动作：当作装饰音，不超过 30% 音量，每拍最多 2 个，没有任何惩罚。
func ghost_note(sample_name: String, cents: float = 0.0) -> void:
	if sample_name == "":
		return
	if not Sfx.ghost_ok("%d_%s" % [player.id, slot], floori(Clock.beat)):
		return
	var v: float = float(Judge.cfg["ghost_vol"]) * game.slot_mix(slot, player)
	Sfx.play(sample_name, Sfx.lin(v * 0.8), cents, game.bus_for(player, "Inst"))
	Fx.burst(global_position + Vector3(hand.x, hand.y, 0.2) * panel.scale.x, Color(1, 1, 1, 0.5), 2, 1.0, 0.07, 0.3)


# ---- 机器人替身 ----
func _bot_step(now: float, dt: float) -> void:
	var aim: Variant = null
	for t in targets:
		if not is_instance_valid(t) or t.is_queued_for_deletion() or t.state != "wait":
			continue
		var due := _due(t)
		if now >= due - 0.35:
			aim = t.global_position
			if now >= due and not _bot.has(t.get_instance_id()):
				_bot[t.get_instance_id()] = true
				bot_do(t)
			break
	if aim != null:
		var to: Vector3 = aim
		to.z = 0.0
		player.move_to(player.pos.lerp(to, 1.0 - exp(-dt * 16.0)), dt)
	else:
		var home := panel.global_position + Vector3(0, -0.3 * panel.scale.x, 0)
		player.move_to(player.pos.lerp(home, 1.0 - exp(-dt * 3.0)), dt)


func _due(t: Target) -> float:
	var key := t.get_instance_id()
	if not _bot.has(-key):
		var jitter := randfn(0.0, (1.0 - player.skill) * 0.11) + (1.0 - player.skill) * 0.02
		_bot[-key] = t.t_hit + jitter
	return _bot[-key]
