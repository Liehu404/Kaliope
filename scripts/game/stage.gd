class_name Stage
extends Node
## 环幕、灯阵和地板共享频谱、起音和逐段切换的画风。

const CUES := preload("res://data/look_cues.json")
const ROLE_ORDER: Array[String] = ["guitar", "bass", "keys", "drummer"]
const ROLE_COLORS := [0, 2, 1, 3]
const SPECTRUM_BANDS := 16
const ART_ASPECT := Vector2(3.0, 1.0)
const INK_REACH := 24.0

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
@onready var vfx: StageVfx = $World/Vfx
@onready var _concert: Node3D = $World/ConcertSet
@onready var _backdrop: SubViewport = $BackdropMap
@onready var poster: Control = $Wordmark/Poster
@onready var _looks := {
	"fluid": $BackdropMap/Looks/Fluid, "ribbon": $BackdropMap/Looks/Ribbon, "ink": $BackdropMap/Looks/Ink,
}
var _analyzer_effect := AudioEffectSpectrumAnalyzer.new()
var _analyzer: AudioEffectSpectrumAnalyzerInstance
var _frequencies := PackedFloat32Array()
var _levels := PackedFloat32Array()
var _spec_elapsed := 0.0
var _impact := 0.0
var _t := 0.0
@onready var _seat_lights := {
	"guitar": $World/Studio/GuitarKey, "bass": $World/Studio/BassKey,
	"keys": $World/Studio/KeysKey, "drummer": $World/Studio/DrumKey,
}
var _light_energy := {}
var _light_colors := {}
var _floor: ShaderMaterial
var _spots := PackedVector4Array()
var _art_performers := PackedVector4Array()
var _art_colors := PackedVector4Array()
var _art_strikes := PackedVector4Array()
var _art_tracks := PackedVector4Array()
var _track_colors := PackedVector4Array()
var _ripples := PackedVector4Array()
var _ripple_colors := PackedVector4Array()
var _ripple_voices := PackedVector4Array()
var _note_lights := PackedVector4Array()
var _note_colors := PackedVector4Array()
var _note_rates := PackedFloat32Array()
var _combo_flash := 0.0
var _next_ripple := 0
var _performing := false
var _reveal := 1.0
var _ink_weight := 0.0
var _ink_origin := Vector3.ZERO
var _ink_time := INF
var _ink_wave := Vector4.ZERO
var _outgoing: ColorRect
var _reveal_tw: Tween


func _ready() -> void:
	var bus := AudioServer.get_bus_index("Bed")
	_levels.resize(SPECTRUM_BANDS)
	for i in SPECTRUM_BANDS + 1:
		_frequencies.append(40.0 * pow(250.0, float(i) / SPECTRUM_BANDS))
	if bus >= 0:
		_analyzer_effect.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
		var index := AudioServer.get_bus_effect_count(bus)
		AudioServer.add_bus_effect(bus, _analyzer_effect)
		_analyzer = AudioServer.get_bus_effect_instance(bus, index)
	for member in $Band.get_children():
		if member is Performer:
			members[member.role] = member
			_light_energy[member.role] = _seat_lights[member.role].light_energy
			_light_colors[member.role] = _seat_lights[member.role].light_color
			member.place(member.position, member.rotation_degrees.y)
	if rig != null:
		rig.members = members
	_floor = $World/Floor.get_surface_override_material(0)
	_floor.set_shader_parameter("backdrop_map", _backdrop.get_texture())
	_concert.wall_material.set_shader_parameter("backdrop_map", _backdrop.get_texture())
	_spots.resize(4)
	_art_performers.resize(4)
	_art_strikes.resize(4)
	for lane: int in ROLE_COLORS:
		_art_colors.append(_linear(G.TRACK_COLORS[lane]))
	for tint: Color in G.TRACK_COLORS:
		_track_colors.append(_linear(tint))
	_art_tracks.resize(_track_colors.size())
	_ripples.resize(6)
	_ripple_colors.resize(6)
	_ripple_voices.resize(6)
	_note_lights.resize(4)
	_note_colors.resize(4)
	_note_rates.resize(4)
	for layer: ColorRect in _looks.values():
		var material := layer.material as ShaderMaterial
		material.set_shader_parameter("aspect", ART_ASPECT)
		material.set_shader_parameter("focus", Vector2(1.5, 0.42))
		material.set_shader_parameter("perf_col", _art_colors)
	director.cue.connect(func(next: String, seconds: float): set_look(next, false, seconds))
	set_look(title_look, true)


func _exit_tree() -> void:
	var bus := AudioServer.get_bus_index("Bed")
	if bus >= 0:
		for i in AudioServer.get_bus_effect_count(bus):
			if AudioServer.get_bus_effect(bus, i) == _analyzer_effect:
				AudioServer.remove_bus_effect(bus, i)
				break


## 切换画风。新画风盖在旧画风上方，用噪声边界液化推开，转场结束后旧画风隐藏。
func set_look(name: String, instant := false, seconds := -1.0) -> void:
	if not _looks.has(name) or (name == look and not instant):
		return
	look = name
	var ink := 1.0 if name == "ink" else 0.0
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
		_ink_weight = ink
		for key: String in _looks:
			if _looks[key] != incoming:
				_looks[key].hide()
		_outgoing = null
		return
	_reveal = 0.0
	var length := Clock.beat_len * 3.0 if seconds < 0.0 else seconds
	var downbeat := name == "ink" and _performing
	if downbeat:
		length = minf(length, Clock.beat_len * 1.65)
		_chorus_hit(length)
	_reveal_tw = create_tween()
	var curve := Tween.TRANS_LINEAR if downbeat else Tween.TRANS_SINE
	_reveal_tw.tween_property(self, "_reveal", 1.0, length).set_trans(curve).set_ease(Tween.EASE_IN_OUT)
	_reveal_tw.parallel().tween_property(self, "_ink_weight", ink, length) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_reveal_tw.tween_callback(func():
		if _outgoing != null:
			_outgoing.hide()
		_outgoing = null)


func _chorus_hit(length: float) -> void:
	var drummer: Performer = members.drummer
	# Both authored chorus downbeats use the crash. The floor starts beneath that cymbal.
	_ink_origin = drummer.marker("crash")
	_ink_time = 0.0
	_impact = 1.0
	drummer.play(0.0, 1.0)
	vfx.ink_burst(_ink_origin)
	if rig != null:
		rig.chorus_hit(length)


## 把起音的轨道色和力度映射到乐手脚下，同时驱动后墙声波。
func strike(member: Performer, strength: float, tint: Color, hit: int, drum_piece := "", lane := -1,
		timbre := ConcertTimbre.UNKNOWN, combo := 0) -> void:
	if hit == StageVfx.Hit.MISS:
		return
	var color := _linear(tint)
	var profile := ConcertTimbre.fallback(member.role, drum_piece) if timbre == ConcertTimbre.UNKNOWN else timbre
	var role: int = StageVfx.TRACK_SHAPE[member.role]
	var force := strength * (0.41 if hit == StageVfx.Hit.FREE else 1.0)
	var chain := clampf(float(combo) / 24.0, 0.0, 1.0) if hit != StageVfx.Hit.FREE else 0.0
	_impact = maxf(_impact, force * 0.45)
	var contact := member.marker(drum_piece)
	_ripples[_next_ripple] = Vector4(contact.x, contact.z, 0.0, force)
	_ripple_colors[_next_ripple] = color
	_ripple_voices[_next_ripple] = Vector4(role, profile.x, profile.y, member.global_rotation.y)
	_next_ripple = (_next_ripple + 1) % _ripples.size()
	_note_lights[role] = Vector4(0.0, force, profile.y, chain)
	_note_rates[role] = lerpf(1.25, 0.76, profile.z)
	_note_colors[role] = color
	if lane >= 0 and lane < _art_tracks.size():
		_art_tracks[lane] = Vector4(force, 0.0, _art_x(contact.x), 0.0)
		_track_colors[lane] = color
	if _performing:
		vfx.strike(member.role, contact, member.global_rotation.y, tint, strength, hit, profile, combo)


func accent_section() -> void:
	if _performing and Clock.beat >= 4.0 and _ink_time > 0.15:
		vfx.accent(G.pal_to[3].lerp(Color("ffd694"), 0.43))


func accent_combo(combo: int) -> void:
	if _performing and combo > 0 and combo % 12 == 0 and _ink_time > 0.15:
		_combo_flash = 1.0


func focus_instrument(slot: String) -> Performer:
	var role: String = {"drums": "drummer", "shaker": "drummer", "bass": "bass",
		"keys": "keys", "marimba": "keys", "chords": "keys"}.get(slot, "guitar")
	var target: Performer = members.get(role)
	# 没有对应乐手时保持当前主体，避免 members[role] 报错
	if target == null:
		return soloist
	if soloist:
		soloist.featured = false
	soloist = target
	soloist.featured = true
	return soloist


func show_poster(text: String, sub: String, completion := -1.0) -> void:
	poster.present(text, sub, completion)


func set_editor_covered(covered: bool) -> void:
	$Band.visible = not covered
	$World.visible = not covered
	_backdrop.render_target_update_mode = SubViewport.UPDATE_DISABLED if covered else SubViewport.UPDATE_ALWAYS
	$Wordmark.visible = not covered and not _performing
	if covered:
		vfx.clear()


func set_performing(on: bool) -> void:
	_performing = on
	$Wordmark.visible = not on
	if on:
		director.begin()
	else:
		director.end()
		for member: Performer in members.values():
			member.featured = false
			member.held = false
		soloist = null
	_impact = 0.0
	_combo_flash = 0.0
	_note_lights.fill(Vector4.ZERO)
	_ripples.fill(Vector4.ZERO)
	_art_tracks.fill(Vector4.ZERO)
	_ink_time = INF
	_ink_wave = Vector4.ZERO
	for lane in _track_colors.size():
		_track_colors[lane] = _linear(G.TRACK_COLORS[lane])
	vfx.clear()


func _update_spectrum(dt: float) -> void:
	# Sample the analyzer at up to 30 Hz while animation and the score keep the render cadence.
	_spec_elapsed += dt
	if _spec_elapsed + 0.00001 < 1.0 / 30.0:
		return
	var elapsed := _spec_elapsed
	_spec_elapsed = 0.0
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
		_levels[i] = lerpf(_levels[i], target, 1.0 - exp(-elapsed * rate))


func _process(dt: float) -> void:
	# 3D 舞台不便宜（着色器墙面、乐队模型、辉光）；标谱器盖住它时直接停掉整段更新
	if G.editor_covering:
		return
	_t += dt
	_ink_time += dt
	if _ink_time < INF:
		if look == "ink":
			_ink_wave = Vector4(_ink_origin.x, _ink_origin.z, _reveal * INK_REACH, 1.0)
		else:
			_ink_wave = Vector4(_ink_origin.x, _ink_origin.z, INK_REACH, _ink_weight)
	_update_spectrum(dt)
	_impact *= exp(-dt * 5.0)
	_combo_flash *= exp(-dt * 5.6)
	for i in _note_lights.size():
		if _note_lights[i].y > 0.0:
			_note_lights[i].x += dt * _note_rates[i]
			if _note_lights[i].x > 1.25:
				_note_lights[i].y = 0.0
	for i in _ripples.size():
		var rp := _ripples[i]
		if rp.w > 0.0:
			rp.z += dt
			if rp.z > 3.0:
				rp.w = 0.0
			_ripples[i] = rp
	for i in _art_tracks.size():
		if _art_tracks[i].x > 0.0:
			_art_tracks[i].y += dt
	for i in ROLE_ORDER.size():
		var member: Performer = members[ROLE_ORDER[i]]
		member.beat = Clock.beat
		member.bpm = Clock.bpm
		var lamp: SpotLight3D = _seat_lights[member.role]
		var lamp_base: Color = _light_colors[member.role]
		var separation := Vector2(member.global_position.x, member.global_position.z).distance_to(Vector2(_ink_wave.x, _ink_wave.y))
		var changed := smoothstep(separation, separation + 1.25, _ink_wave.z) * _ink_wave.w
		var peak := exp(-absf(separation - _ink_wave.z + 0.33) * 1.55) * _ink_wave.w
		lamp.light_color = lamp_base.lerp(Color("d2e0ff") if i % 2 == 0 else Color("fbe0be"), changed * 0.74)
		lamp.light_energy = float(_light_energy[member.role]) * (1.0 + member.energy * 0.12 + peak * 0.43)
		member.pulse = G.beat_pulse
		_spots[i] = Vector4(member.position.x, member.position.z, member.energy, 1.0 if member.featured else 0.0)
		_art_performers[i] = Vector4(_art_x(member.global_position.x), 0.30 + i * 0.073,
			member.energy, _spots[i].w)
	if _floor != null:
		_floor.set_shader_parameter("spots", _spots)
		_floor.set_shader_parameter("ripples", _ripples)
		_floor.set_shader_parameter("ripple_col", _ripple_colors)
		_floor.set_shader_parameter("ripple_voice", _ripple_voices)
		_floor.set_shader_parameter("T", _t)
		_floor.set_shader_parameter("ink_weight", _ink_weight)
		_floor.set_shader_parameter("ink_wave", _ink_wave)
	_concert.drive(_t, _levels, _impact, _ink_weight, _ink_wave)
	_concert.note_lights(_note_lights, _spots, _note_colors, _combo_flash)
	for i in _art_strikes.size():
		var index := posmod(_next_ripple - 1 - i, _ripples.size())
		var strike_data := _ripples[index]
		_art_strikes[i] = Vector4(_art_x(strike_data.x), 0.37 - strike_data.y * 0.032,
			strike_data.z, strike_data.w)
	var layer: ColorRect = _looks[look]
	(_looks.ink.material as ShaderMaterial).set_shader_parameter("ink_wave", _ink_wave if look == "ink" else Vector4.ZERO)
	_drive_art(layer.material, _reveal)
	if _outgoing != null and _outgoing.visible:
		_drive_art(_outgoing.material, 1.0)


func _art_x(world_x: float) -> float:
	return (0.5 + world_x / 22.0) * ART_ASPECT.x


func _linear(tint: Color) -> Vector4:
	var color := tint.srgb_to_linear()
	return Vector4(color.r, color.g, color.b, 1.0)


func _drive_art(material: ShaderMaterial, reveal: float) -> void:
	material.set_shader_parameter("reveal", reveal)
	material.set_shader_parameter("T", _t)
	material.set_shader_parameter("impact", _impact)
	material.set_shader_parameter("bands", _levels)
	material.set_shader_parameter("strikes", _art_strikes)
	material.set_shader_parameter("perf", _art_performers)
	material.set_shader_parameter("trk", _art_tracks)
	material.set_shader_parameter("trk_col", _track_colors)
