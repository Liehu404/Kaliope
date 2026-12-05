class_name Stage
extends Node
## 舞台：背景是三种全屏着色器画风（按歌曲进程由 LookDirector 切换），前景是 3D 的火柴人乐队和地面。
## 3D 世界用 Environment 的画布背景模式，画风着色器就是天空，镜头环绕时背景按方位角平移形成视差。
## 读取 Bed 总线的 16 段频谱，把频谱、命中波前、乐手光点和十条轨的起音交给着色器。
## 全部颜色取全局色板，换段落时三种画风一起换色。

const CUES := preload("res://data/look_cues.json")
## 乐手站位，台前到台后，人物朝 +Z 面向镜头。键盘手在后排中央偏右，鼓手在最后。
const SPOTS := {
	"guitar": [Vector3(-1.5, 0.0, 0.7), 12.0],
	"bass": [Vector3(-3.4, 0.0, 0.0), 20.0],
	"keys": [Vector3(1.6, 0.0, 0.2), -10.0],
	"drummer": [Vector3(0.1, 0.0, -2.1), 0.0],
}
## 背景每度方位角平移的画面比例。越大视差越明显。
const PARALLAX_AZ := 0.0042
const PARALLAX_EL := 0.0050
const ROLE_ORDER: Array[String] = ["guitar", "bass", "keys", "drummer"]
## 乐手对应的演奏轨序号，决定乐手光点的颜色。
const ROLE_TRACK := {"guitar": 0, "keys": 1, "bass": 2, "drummer": 3}
const SPECTRUM_BANDS := 16
const TRACKS := 10

var rig: CamRig:
	set(value):
		rig = value
		if rig != null:
			rig.members = members
var members := {}
var soloist: Performer
var look := ""
var title_look: String = CUES.data.title
var results_look: String = CUES.data.results

@onready var director: LookDirector = $Director
@onready var poster: Label = $Wordmark/TitlePoster
@onready var poster_sub: Label = $Wordmark/SubtitlePoster
@onready var title_text := poster.text
@onready var subtitle_text := poster_sub.text
@onready var _looks := {
	"fluid": $Looks/Fluid, "ribbon": $Looks/Ribbon, "ink": $Looks/Ink,
}
@onready var _wordmark := poster.get_theme_font("font")
@onready var _poster_top := poster.offset_top
@onready var _poster_bottom := poster.offset_bottom

var _analyzer_effect := AudioEffectSpectrumAnalyzer.new()
var _analyzer: AudioEffectSpectrumAnalyzerInstance
var _frequencies := PackedFloat32Array()
var _levels := PackedFloat32Array()
var _strikes := PackedVector4Array()
var _next_strike := 0
var _track_state := PackedVector4Array()
var _perf := PackedVector4Array()
var _perf_colors := PackedVector4Array()
var _track_colors := PackedVector4Array()
var _impact := 0.0
var _t := 0.0
var _floor: ShaderMaterial
var _spots := PackedVector4Array()
var _spot_colors := PackedVector4Array()
var _ripples := PackedVector4Array()
var _ripple_colors := PackedVector4Array()
var _next_ripple := 0
var _focus := Vector2(0.9, 0.5)
var _parallax := Vector2.ZERO
var _zoom := 1.0
var _performing := false
var _reveal := 1.0
var _outgoing: ColorRect
var _poster_tw: Tween
var _reveal_tw: Tween
# 性能：着色器参数脏检查 + 频谱隔帧采样。核显上每帧少下发一次能明显减少音频欠载。
var _spec_acc := 0.0
var _last_aspect := Vector2.ZERO
var _poster_col := Color(-1, -1, -1)


func _ready() -> void:
	var bus := AudioServer.get_bus_index("Bed")
	_levels.resize(SPECTRUM_BANDS)
	for i in SPECTRUM_BANDS + 1:
		_frequencies.append(40.0 * pow(250.0, float(i) / SPECTRUM_BANDS))
	_strikes.resize(4)
	_perf.resize(4)
	_perf_colors.resize(4)
	_track_state.resize(TRACKS)
	_track_colors.resize(TRACKS)
	if bus >= 0:
		_analyzer_effect.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
		var index := AudioServer.get_bus_effect_count(bus)
		AudioServer.add_bus_effect(bus, _analyzer_effect)
		_analyzer = AudioServer.get_bus_effect_instance(bus, index)
	for member in $Band.get_children():
		if member is Performer:
			members[member.role] = member
			var spot: Array = SPOTS[member.role]
			member.place(spot[0], spot[1])
	if rig != null:
		rig.members = members
	_floor = $World/Floor.get_surface_override_material(0)
	_spots.resize(4)
	_spot_colors.resize(4)
	_ripples.resize(6)
	_ripple_colors.resize(6)
	for i in ROLE_ORDER.size():
		var c := G.TRACK_COLORS[ROLE_TRACK[ROLE_ORDER[i]]].srgb_to_linear()
		_perf_colors[i] = Vector4(c.r, c.g, c.b, 1.0)
	for i in TRACKS:
		var c := G.TRACK_COLORS[i].srgb_to_linear()
		_track_colors[i] = Vector4(c.r, c.g, c.b, 1.0)
	director.cue.connect(set_look)
	set_look(title_look, true)


func _exit_tree() -> void:
	var bus := AudioServer.get_bus_index("Bed")
	if bus >= 0:
		for i in AudioServer.get_bus_effect_count(bus):
			if AudioServer.get_bus_effect(bus, i) == _analyzer_effect:
				AudioServer.remove_bus_effect(bus, i)
				break


## 切换画风。新画风盖在旧画风上方，用噪声边界液化推开，转场结束后旧画风隐藏。
func set_look(name: String, instant := false) -> void:
	if name == look or not _looks.has(name):
		return
	look = name
	var incoming: ColorRect = _looks[name]
	if _reveal_tw:
		_reveal_tw.kill()
	# 转场中途再次切换时，上一次的旧画风直接收掉，只保留当前可见的一层作为新的旧画风。
	if _outgoing != null and _outgoing != incoming:
		_outgoing.hide()
	_outgoing = null
	for key: String in _looks:
		var layer: ColorRect = _looks[key]
		if layer != incoming and layer.visible:
			_outgoing = layer
	incoming.get_parent().move_child(incoming, -1)
	incoming.show()
	if instant or _outgoing == null:
		_reveal = 1.0
		for key: String in _looks:
			if _looks[key] != incoming:
				_looks[key].hide()
		_outgoing = null
		return
	_reveal = 0.0
	_reveal_tw = create_tween()
	_reveal_tw.tween_property(self, "_reveal", 1.0, Clock.beat_len * 3.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_reveal_tw.tween_callback(func():
		if _outgoing != null:
			_outgoing.hide()
		_outgoing = null)


## 乐手起音：在其光点处落下一圈波前，并点亮对应的轨道。lane 为演奏轨序号，缺省时按乐手推断。
func strike(member: Performer, strength: float, lane := -1) -> void:
	var pos := _to_shader_p(_to_p(member.marker()))
	_strikes[_next_strike] = Vector4(pos.x, pos.y, 0.0, strength)
	_next_strike = (_next_strike + 1) % _strikes.size()
	_impact = maxf(_impact, strength)
	var c: Color = G.TRACK_COLORS[ROLE_TRACK.get(member.role, 0)].srgb_to_linear()
	_ripples[_next_ripple] = Vector4(member.position.x, member.position.z + 0.3, 0.0, strength)
	_ripple_colors[_next_ripple] = Vector4(c.r, c.g, c.b, 1.0)
	_next_ripple = (_next_ripple + 1) % _ripples.size()
	var track := lane if lane >= 0 else int(ROLE_TRACK.get(member.role, 0))
	if track >= 0 and track < TRACKS:
		_track_state[track] = Vector4(strength, 0.0, pos.x, 0.0)


func focus_instrument(slot: String) -> Performer:
	var role: String = {"drums": "drummer", "shaker": "drummer", "bass": "bass",
		"keys": "keys", "marimba": "keys", "chords": "keys"}.get(slot, "guitar")
	if soloist:
		soloist.featured = false
	soloist = members[role]
	soloist.featured = true
	return soloist


## 字标上浮并淡入。演奏中字标隐藏，留出总谱。
func show_poster(text: String, sub: String = "", kind: String = "cn") -> void:
	poster.add_theme_font_override("font", _wordmark if text == title_text else G.font(kind))
	poster.text = text
	poster_sub.text = sub
	poster_sub.visible = sub != ""
	poster.visible = not _performing
	poster_sub.visible = poster_sub.visible and not _performing
	if _poster_tw:
		_poster_tw.kill()
	poster.modulate.a = 0.0
	poster_sub.modulate.a = 0.0
	poster.offset_top = _poster_top + 18.0
	poster.offset_bottom = _poster_bottom + 18.0
	_poster_tw = create_tween().set_parallel(true)
	_poster_tw.tween_property(poster, "modulate:a", 1.0, 0.9).set_trans(Tween.TRANS_SINE)
	_poster_tw.tween_property(poster_sub, "modulate:a", 1.0, 1.2).set_trans(Tween.TRANS_SINE)
	_poster_tw.tween_property(poster, "offset_top", _poster_top, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_poster_tw.tween_property(poster, "offset_bottom", _poster_bottom, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func set_editor_covered(covered: bool) -> void:
	$Band.visible = not covered
	$World.visible = not covered
	$Looks.visible = not covered
	$Wordmark.visible = not covered


func set_performing(on: bool) -> void:
	_performing = on
	poster.visible = not on
	poster_sub.visible = false
	if on:
		director.begin()
	else:
		director.end()
		for member: Performer in members.values():
			member.featured = false
			member.held = false
		soloist = null
	_impact = 0.0
	_strikes.fill(Vector4.ZERO)
	_track_state.fill(Vector4.ZERO)


func _aspect() -> Vector2:
	var size := get_viewport().get_visible_rect().size
	var a := Vector2(size.x / maxf(size.y, 1.0), 1.0)
	# 缓存：视口尺寸不变时不每帧重算并推给着色器
	if a.is_equal_approx(_last_aspect):
		return _last_aspect
	_last_aspect = a
	return a


## 世界坐标投到 P 空间：原点在屏幕左下，y 向上，高度为 1，宽度为 aspect.x。
func _to_p(world: Vector3) -> Vector2:
	var cam: Camera3D = rig.camera if rig != null else null
	var aspect := _aspect()
	if cam == null or cam.is_position_behind(world):
		return aspect * 0.5
	var size := get_viewport().get_visible_rect().size
	var px := cam.unproject_position(world)
	return Vector2(px.x / size.y, 1.0 - px.y / size.y)


## 屏幕 P 空间换到画风着色器的 P 空间：着色器里有缩放和视差平移（look_common 的 view_p），
## 要对同一个变换取反，背景里的光点才会落在 3D 乐手身上。
func _to_shader_p(screen_p: Vector2) -> Vector2:
	var aspect := _aspect()
	var uv := Vector2(screen_p.x / aspect.x, screen_p.y)
	return ((uv - Vector2(0.5, 0.5)) / _zoom + Vector2(0.5, 0.5) + _parallax) * aspect


func _update_spectrum(dt: float) -> void:
	# 隔帧采样：get_magnitude_for_frequency_range 每次都会拷一份 FFT，16 次/帧在核显上是负担。
	# 用累计 dt 做平滑，包络衰减速度不变。
	_spec_acc += dt
	if Engine.get_process_frames() % 2 != 0:
		return
	var sdt := _spec_acc
	_spec_acc = 0.0
	for i in SPECTRUM_BANDS:
		var target := 0.0
		if _analyzer != null:
			var magnitude := _analyzer.get_magnitude_for_frequency_range(_frequencies[i], _frequencies[i + 1])
			var db := linear_to_db(maxf(0.0001, maxf(magnitude.x, magnitude.y)))
			target = clampf((db + 64.0) / 48.0, 0.0, 1.0)
		# 静音待机时用缓慢的呼吸代替，标题页不会是静止的。
		var idle := 0.10 + 0.05 * sin(_t * 0.9 + i * 0.6) + 0.07 * G.beat_pulse * (1.0 - float(i) / SPECTRUM_BANDS)
		target = maxf(target, idle)
		var rate := 20.0 if target > _levels[i] else 5.5
		_levels[i] = lerpf(_levels[i], target, 1.0 - exp(-sdt * rate))


## 值真有变化才下发（set_shader_parameter 会跨到渲染服务；数组每次都要整体拷贝）。
func _sp(m: ShaderMaterial, key: String, v: Variant) -> void:
	if m.get_shader_parameter(key) != v:
		m.set_shader_parameter(key, v)


func _push(layer: ColorRect, reveal: float, aspect: Vector2) -> void:
	var m := layer.material as ShaderMaterial
	_sp(m, "T", _t)
	_sp(m, "reveal", reveal)
	_sp(m, "aspect", aspect)
	_sp(m, "focus", _focus)
	_sp(m, "cam", _parallax)
	_sp(m, "zoom", _zoom)
	_sp(m, "impact", _impact)
	_sp(m, "bands", _levels)
	_sp(m, "strikes", _strikes)
	_sp(m, "perf", _perf)
	_sp(m, "perf_col", _perf_colors)
	_sp(m, "trk", _track_state)
	_sp(m, "trk_col", _track_colors)


func _process(dt: float) -> void:
	# 3D 舞台不便宜（着色器墙面、乐队模型、辉光）；标谱器盖住它时直接停掉整段更新
	if G.editor_covering:
		return
	_t += dt
	_update_spectrum(dt)
	_impact *= exp(-dt * 5.0)
	for i in _strikes.size():
		var s := _strikes[i]
		if s.w > 0.0:
			s.z += dt
			if s.z > 3.2:
				s.w = 0.0
			_strikes[i] = s
	for i in TRACKS:
		var s := _track_state[i]
		s.y += dt
		_track_state[i] = s
	for i in _ripples.size():
		var rp := _ripples[i]
		if rp.w > 0.0:
			rp.z += dt
			if rp.z > 3.0:
				rp.w = 0.0
			_ripples[i] = rp
	var aspect := _aspect()
	if rig != null and rig.camera != null:
		# 背景随镜头方位平移，乐手的光点投在他们头顶，所以背景里的光和 3D 乐手重合。
		_parallax = Vector2(-rig.az * PARALLAX_AZ, rig.el * PARALLAX_EL)
		_zoom = 1.0 + 0.0022 * (10.0 - rig.distance) + _impact * 0.02
		var centre := _to_p(rig._band_at + Vector3(0.0, 1.0, 0.0))
		_focus = _to_shader_p(centre)
	for i in ROLE_ORDER.size():
		var member: Performer = members[ROLE_ORDER[i]]
		member.beat = Clock.beat
		member.bpm = Clock.bpm
		member.pulse = G.beat_pulse
		var pos := _to_shader_p(_to_p(member.head() + Vector3(0.0, 0.05, 0.0)))
		_perf[i] = Vector4(pos.x, pos.y, member.energy, 1.0 if member.featured else 0.0)
		_spots[i] = Vector4(member.position.x, member.position.z, member.energy, 1.0 if member.featured else 0.0)
		_spot_colors[i] = _perf_colors[i]
	if _floor != null:
		_floor.set_shader_parameter("spots", _spots)
		_floor.set_shader_parameter("spot_col", _spot_colors)
		_floor.set_shader_parameter("ripples", _ripples)
		_floor.set_shader_parameter("ripple_col", _ripple_colors)
	var layer: ColorRect = _looks[look]
	_push(layer, _reveal, aspect)
	if _outgoing != null and _outgoing.visible:
		_push(_outgoing, 1.0, aspect)
	var pal := G.pal
	# 色板稳定时值不变，避免每帧触发 Label 重绘
	if pal[4] != _poster_col:
		_poster_col = pal[4]
		poster.add_theme_color_override("font_color", pal[4])
		poster_sub.add_theme_color_override("font_color", pal[3].lerp(pal[4], 0.5))
