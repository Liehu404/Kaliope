class_name Stage
extends Node3D
## 舞台：液化背景墙、地面、太阳盘、漂浮的几何体、聚光束、段落名大字。
## 全部取全局色板，换段落时整张画面一起换色。

const Member := preload("res://scripts/game/band_member.gd")
var members := {}
var soloist: Member
@onready var wall: MeshInstance3D = $Backdrop
@onready var wall_mat: ShaderMaterial = wall.material_override
@onready var floor_mesh: MeshInstance3D = $Floor
@onready var floor_mat: ShaderMaterial = floor_mesh.material_override
@onready var sun: MeshInstance3D = $Sun
@onready var poster: Label3D = $TitlePoster
@onready var poster_sub: Label3D = $SubtitlePoster
@onready var _sun_rotation := sun.rotation.z
@onready var _sun_scale := sun.scale
@onready var title_text := poster.text
@onready var subtitle_text := poster_sub.text
@onready var _poster_color := poster.modulate
@onready var _poster_position := poster.position
@onready var _poster_scale := poster.scale
@onready var _poster_rotation := poster.rotation.z

var beams: Array[Node3D] = []
var beam_mats: Array[StandardMaterial3D] = []
var _beam_rotations := PackedFloat32Array()
var _t := 0.0
var _poster_tw: Tween


func _ready() -> void:
	for member in $Band.get_children():
		if member is Member:
			members[member.role] = member
	for beam in $Beams.get_children():
		beams.append(beam)
		beam_mats.append(beam.get_node("Cone").material_override)
		_beam_rotations.append(beam.rotation.z)


func focus_instrument(slot: String) -> Member:
	var role: String = {"drums":"drummer","shaker":"drummer","bass":"bass",
		"keys":"keys","marimba":"keys","chords":"keys"}.get(slot,"guitar")
	if soloist:
		soloist.featured = false
	soloist = members[role]
	soloist.featured = true
	soloist.show_instrument("guitar" if slot == "lead" else slot)
	return soloist


## 段落切换：大字从下方弹入，旧字冲出
func show_poster(text: String, sub: String = "", kind: String = "cn") -> void:
	poster.font = G.font(kind)
	poster.text = text
	poster_sub.text = sub
	if _poster_tw:
		_poster_tw.kill()
	poster.scale = _poster_scale * Vector3(0.6, 0.6, 1.0)
	poster.position.y = _poster_position.y - 2.65
	poster.rotation.z = _poster_rotation - deg_to_rad(4.0)
	_poster_tw = create_tween().set_parallel(true)
	_poster_tw.tween_property(poster, "scale", _poster_scale, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_poster_tw.tween_property(poster, "position:y", _poster_position.y, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_poster_tw.tween_property(poster, "rotation:z", _poster_rotation, 0.55)


func set_performing(on: bool) -> void:
	poster.visible = true
	poster_sub.visible = false
	if not on:
		for member in members.values():
			member.featured = false
			member.show_instrument(member.role)
		soloist = null
	wall_mat.set_shader_parameter("impact", 0.0)


func _process(dt: float) -> void:
	_t += dt
	wall_mat.set_shader_parameter("T", _t)
	floor_mat.set_shader_parameter("T", _t)
	var bp := G.beat_pulse
	var pal := G.pal
	sun.scale = _sun_scale * (1.0 + bp * 0.012)
	sun.rotation.z = _sun_rotation + _t * 0.05
	for i in beams.size():
		var b := beams[i]
		b.rotation.z = _beam_rotations[i] + (sin(_t * 0.35 + i * 1.7) - sin(i * 1.7)) * 0.28
		beam_mats[i].albedo_color = Color(pal[4].r, pal[4].g, pal[4].b, 0.045 + 0.05 * G.energy + 0.03 * bp)
	poster.modulate = _poster_color
	poster.outline_modulate = pal[0]
	poster_sub.modulate = pal[4]
	poster_sub.outline_modulate = pal[0]
	poster.position.x = _poster_position.x + sin(_t * 0.3) * 0.2
