class_name Stage
extends Node3D
## 舞台的频谱墙读取 Bed 总线，地面显示乐手触发的波前。
## 全部取全局色板，换段落时整张画面一起换色。

const Member := preload("res://scripts/game/band_member.gd")
var members := {}
var soloist: Member
@onready var wall: MeshInstance3D = $Backdrop
@onready var wall_mat: ShaderMaterial = wall.material_override
@onready var floor_mesh: MeshInstance3D = $Floor
@onready var floor_mat: ShaderMaterial = floor_mesh.material_override
@onready var poster: Label3D = $TitlePoster
@onready var poster_sub: Label3D = $SubtitlePoster
@onready var _wordmark := poster.font
@onready var title_text := poster.text
@onready var subtitle_text := poster_sub.text
@onready var _poster_color := poster.modulate
@onready var _poster_position := poster.position
@onready var _poster_scale := poster.scale

var beams: Array[Node3D] = []
var _beam_rotations := PackedFloat32Array()
const SPECTRUM_BANDS := 16
var _analyzer_effect := AudioEffectSpectrumAnalyzer.new()
var _analyzer: AudioEffectSpectrumAnalyzerInstance
var _frequencies := PackedFloat32Array()
var _levels := PackedFloat32Array()
var _strikes := PackedVector4Array()
var _next_strike := 0
var _impact := 0.0
var _t := 0.0
var _poster_tw: Tween


func _ready() -> void:
	var bus := AudioServer.get_bus_index("Bed")
	_levels.resize(SPECTRUM_BANDS)
	for i in SPECTRUM_BANDS + 1:
		_frequencies.append(40.0 * pow(250.0, float(i) / SPECTRUM_BANDS))
	_strikes.resize(4)
	if bus >= 0:
		_analyzer_effect.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024
		var index := AudioServer.get_bus_effect_count(bus)
		AudioServer.add_bus_effect(bus, _analyzer_effect)
		_analyzer = AudioServer.get_bus_effect_instance(bus, index)
	for member in $Band.get_children():
		if member is Member:
			members[member.role] = member
	var feet := PackedVector2Array()
	for member: Member in members.values():
		feet.append(Vector2(member.global_position.x, member.global_position.z))
	floor_mat.set_shader_parameter("feet", feet)
	for beam in $Beams.get_children():
		beams.append(beam)
		_beam_rotations.append(beam.rotation.z)


func _exit_tree() -> void:
	var bus := AudioServer.get_bus_index("Bed")
	if bus >= 0:
		for i in AudioServer.get_bus_effect_count(bus):
			if AudioServer.get_bus_effect(bus, i) == _analyzer_effect:
				AudioServer.remove_bus_effect(bus, i)
				break


func strike(member: Node3D, strength: float) -> void:
	var pos := member.global_position
	_strikes[_next_strike] = Vector4(pos.x, pos.z, _t, strength)
	_next_strike = (_next_strike + 1) % _strikes.size()
	floor_mat.set_shader_parameter("strikes", _strikes)
	_impact = maxf(_impact, strength)


func _update_spectrum(dt: float) -> void:
	if _analyzer == null:
		return
	for i in SPECTRUM_BANDS:
		var magnitude := _analyzer.get_magnitude_for_frequency_range(_frequencies[i], _frequencies[i + 1])
		var db := linear_to_db(maxf(0.0001, maxf(magnitude.x, magnitude.y)))
		var target := clampf((db + 64.0) / 48.0, 0.0, 1.0)
		var rate := 20.0 if target > _levels[i] else 5.5
		_levels[i] = lerpf(_levels[i], target, 1.0 - exp(-dt * rate))
	wall_mat.set_shader_parameter("bands", _levels)


func focus_instrument(slot: String) -> Member:
	var role: String = {"drums":"drummer","shaker":"drummer","bass":"bass",
		"keys":"keys","marimba":"keys","chords":"keys"}.get(slot,"guitar")
	if soloist:
		soloist.featured = false
	soloist = members[role]
	soloist.featured = true
	soloist.show_instrument("guitar" if slot == "lead" else slot)
	return soloist


## 段落字标向上移入并舒展到场景中设定的尺寸。
func show_poster(text: String, sub: String = "", kind: String = "cn") -> void:
	poster.font = _wordmark if text == title_text else G.font(kind)
	poster.text = text
	poster_sub.text = sub
	if _poster_tw:
		_poster_tw.kill()
	poster.scale = _poster_scale * 0.985
	poster.position.y = _poster_position.y - 0.20
	_poster_tw = create_tween().set_parallel(true)
	_poster_tw.tween_property(poster, "scale", _poster_scale, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_poster_tw.tween_property(poster, "position:y", _poster_position.y, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func set_performing(on: bool) -> void:
	poster.visible = true
	poster_sub.visible = false
	if not on:
		for member in members.values():
			member.featured = false
			member.show_instrument(member.role)
		soloist = null
	_impact = 0.0
	_strikes.fill(Vector4.ZERO)
	floor_mat.set_shader_parameter("strikes", _strikes)
	wall_mat.set_shader_parameter("impact", 0.0)


func _process(dt: float) -> void:
	_t += dt
	wall_mat.set_shader_parameter("T", _t)
	floor_mat.set_shader_parameter("T", _t)
	var pal := G.pal
	_update_spectrum(dt)
	_impact *= exp(-dt * 5.0)
	wall_mat.set_shader_parameter("impact", _impact)
	for i in beams.size():
		var b := beams[i]
		b.rotation.z = _beam_rotations[i] + (sin(_t * 0.35 + i * 1.7) - sin(i * 1.7)) * 0.28
	poster.modulate = _poster_color
	poster.outline_modulate = pal[0]
	poster_sub.modulate = pal[4]
	poster_sub.outline_modulate = pal[0]
