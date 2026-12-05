class_name HeadLanes
extends Node3D
## 头顶下落判定：每条可玩轨对应一位乐手，音符从该乐手头顶上方垂直落下，
## 落到头部判定环即「该打」。位置用世界坐标、绑在乐手身上——镜头怎么切都不飘。
##
## 只负责 3D 视觉与空间落点；判定本身仍在 ChartPerformance._press（按动作 + 时机）。

const LANE_ROLE := ["drummer", "bass", "keys"]
const LANE_COLORS := [Color("FF895E"), Color("62DCC0"), Color("B99BFF")]
const LANE_ACTIONS := [3, 3, 2]

## 下落轨道高度（米）：音符从头部上方这么高开始
const FALL_HEIGHT := 3.2
## 提前多久出现（拍）：与谱面宽窗口大致一致，留出反应时间
const LEAD_BEATS := 4.0
## 头部判定环半径
const RING_R := 0.34

var stage: Stage
var chart: Node              # ChartPerformance，用来读 beat / lanes_sec / 命中状态

var _rings: Array = []       # lane -> MeshInstance3D 判定环
var _ring_mat: Array = []
var _tokens: Array = []      # lane -> {index: Node3D}

var _pulse := 0.0


func setup(venue: Stage, perf: Node) -> void:
	stage = venue
	chart = perf
	_tokens = [{}, {}, {}]


func _performer(lane: int) -> Performer:
	if stage == null:
		return null
	return stage.members.get(LANE_ROLE[clampi(lane, 0, 2)])


## 头部世界坐标（含乐手站位与「向前迈半步」）
func _head_pos(lane: int) -> Vector3:
	var p := _performer(lane)
	if p == null:
		return Vector3.ZERO
	return p.head()


func _ring_node(lane: int) -> MeshInstance3D:
	if lane < _rings.size():
		return _rings[lane]
	# 首次创建：判定环
	var mi := MeshInstance3D.new()
	mi.mesh = Geo.ring(RING_R, RING_R * 0.72)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = LANE_COLORS[clampi(lane, 0, 2)]
	mat.emission_enabled = true
	mat.emission = LANE_COLORS[clampi(lane, 0, 2)]
	mat.emission_energy_multiplier = 1.6
	mi.material_override = mat
	mi.rotation_degrees = Vector3(90, 0, 0)   # 环面朝上，像头顶的光圈
	add_child(mi)
	while _rings.size() <= lane:
		_rings.append(null)
		_ring_mat.append(null)
	_rings[lane] = mi
	_ring_mat[lane] = mat
	return mi


func _make_token(lane: int, action: int, is_hold: bool) -> Node3D:
	var root := Node3D.new()
	var col: Color = LANE_COLORS[clampi(lane, 0, 2)]
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	ball.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 1.4
	ball.material_override = mat
	root.add_child(ball)
	if is_hold:
		# 长按音符：套一个环，形状上就和 tap 区分开
		var halo := MeshInstance3D.new()
		halo.mesh = Geo.ring(0.24, 0.18)
		halo.material_override = mat
		root.add_child(halo)
	# 动作数字：始终朝向相机、画在球的前面、不被球遮挡（no_depth_test）
	var l := Geo.label(root, str(action + 1), 0.34, Color.WHITE, "num", Vector3(0, 0, 0.26), 10)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 2
	root.set_meta("lane", lane)
	root.set_meta("action", action)
	add_child(root)
	return root


func _process(dt: float) -> void:
	if chart == null or stage == null:
		return
	_pulse = maxf(0.0, _pulse - dt * 4.0)
	var hud: Node = chart.get("hud")
	var beat: float = float(hud.beat) if hud != null else 0.0
	var lanes_sec: Array = chart.get("lanes_sec")
	if lanes_sec == null:
		return
	var ended: bool = bool(chart.get("_active")) == false
	for lane in 3:
		var p := _performer(lane)
		if p == null:
			continue
		var ring := _ring_node(lane)
		var hp := p.head()
		ring.global_position = hp
		# 环随拍点脉冲
		var sc := 1.0 + _pulse * 0.15
		ring.scale = Vector3(sc, sc, sc)
		var mat: StandardMaterial3D = _ring_mat[lane]
		if mat != null:
			mat.emission_energy_multiplier = 1.3 + _pulse * 1.5
		if ended:
			continue
		var notes: Array = lanes_sec[lane]
		var idx := 0
		while idx < notes.size():
			var e: Dictionary = notes[idx]
			var nb := float(e.get("t", 0.0)) * float(chart.get("_bpm")) / 60.0
			var ahead := nb - beat
			var judged := bool(e.get("judged", false))
			var key := lane * 100000 + idx
			var present: bool = _tokens[lane].has(key)
			# 太远（还没进入视野）或已过（判定完 & 淡出结束）→ 回收
			if ahead > LEAD_BEATS + 1.0 or ahead < -2.0 or (judged and ahead < -0.6):
				if present:
					_tokens[lane][key].queue_free()
					_tokens[lane].erase(key)
				idx += 1
				continue
			var node: Node3D
			if present:
				node = _tokens[lane][key]
			else:
				node = _make_token(lane, int(e.get("sub", 0)), str(e.get("type", "tap")) == "hold")
				_tokens[lane][key] = node
			# 下落：ahead=LEAD_BEATS 在顶部，ahead=0 在头部环
			var f := clampf(ahead / LEAD_BEATS, -0.2, 1.0)
			node.global_position = hp + Vector3(0.0, f * FALL_HEIGHT, 0.0)
			# 命中后缩小淡出；未判定的保持原大小
			if judged and ahead < 0.0:
				node.scale = Vector3.ONE * maxf(0.0, 1.0 + ahead * 1.5)
			else:
				node.scale = Vector3.ONE
			idx += 1


## 命中/漏拍时调用：让头部环闪一下（命中亮、漏拍暗红）
func flash(lane: int, good: bool) -> void:
	var ring := _ring_node(lane)
	if ring == null:
		return
	_pulse = 1.0 if good else 0.5
	var mat: StandardMaterial3D = _ring_mat[lane]
	if mat != null:
		if good:
			mat.albedo_color = LANE_COLORS[clampi(lane, 0, 2)].lerp(Color.WHITE, 0.6)
		else:
			mat.albedo_color = Color(0.65, 0.18, 0.18)


func clear_all() -> void:
	for lane in _tokens.size():
		for key in _tokens[lane]:
			_tokens[lane][key].queue_free()
		_tokens[lane].clear()
