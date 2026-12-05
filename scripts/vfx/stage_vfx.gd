class_name StageVfx
extends Node3D
## Shared stage feedback for the built-in score and imported tracks.

enum Hit { FREE, GOOD, PERFECT, MISS }

const Meshes := preload("res://scripts/vfx/concert_meshes.gd")
const Shape := Meshes.Form
const SHADER := preload("res://shaders/concert_vfx.gdshader")
const ATLAS := preload("res://assets/concert/vfx/strike_atlas.png")
const Drops := preload("res://scripts/vfx/concert_particles.gd")
const INK_SPLASH := preload("res://shaders/ink_splash.gdshader")
const SPLASH_LIFE := 0.72
const TRACK_SHAPE := {"guitar": Shape.GUITAR, "bass": Shape.BASS, "keys": Shape.KEYS, "drummer": Shape.DRUMS}
const MAX_PER_INSTRUMENT := 3
const SLOT_COUNT := MAX_PER_INSTRUMENT * 4 + 1
const LIFE := [0.43, 0.66, 0.47, 0.32, 0.73]
const STAMP_SCALE := [Vector2(0.76, 0.34), Vector2(0.71, 0.26), Vector2(0.72, 0.34),
	Vector2(0.49, 0.31), Vector2.ZERO]
const CRESTS := [5.1, 2.4, 7.0, 4.7, 4.1]
const PRESSURE := [0.12, 0.072, 0.098, 0.063, 0.0]
const RISE_SCALE := [Vector3(0.87, 0.71, 0.48), Vector3(0.88, 0.37, 0.63),
	Vector3(0.89, 0.58, 0.68), Vector3(0.61, 0.66, 0.52), Vector3.ZERO]
const TINT := [Color("4cf7dc"), Color("9783ff"), Color("ffa4ec"), Color("ffc065")]
const ATLAS_REGION := [Vector4(0.0, 0.0, 0.5, 0.5), Vector4(0.5, 0.0, 0.5, 0.5),
	Vector4(0.0, 0.5, 0.5, 0.5), Vector4(0.5, 0.5, 0.5, 0.5)]


class Cue extends Node3D:
	var form: MeshInstance3D
	var stamp: MeshInstance3D
	var rise: MeshInstance3D
	var shape: int
	var age: float
	var life: float
	var width: float
	var gain: float
	var yaw: float
	var flip: float
	var rank: int
	var timbre: Vector3
	var streak: float


var _forms: Array[ArrayMesh] = []
var _columns: Array[ArrayMesh] = []
var _pool: Array[Cue] = []
var _motion := 1.0
var _particles: Drops
var _ink_stamp: MeshInstance3D
var _ink_paint: ShaderMaterial
var _splash_position := Vector3.ZERO
var _splash_t := INF


func _ready() -> void:
	for shape in Shape.size():
		_forms.append(Meshes.surface(shape))
		if shape != Shape.ACCENT:
			_columns.append(Meshes.column(shape))
	var geometry := ShaderMaterial.new()
	geometry.shader = SHADER
	geometry.render_priority = 4
	var sprite := ShaderMaterial.new()
	sprite.shader = SHADER
	sprite.render_priority = 5
	sprite.set_shader_parameter("textured", true)
	sprite.set_shader_parameter("strike_atlas", ATLAS)
	var vertical := ShaderMaterial.new()
	vertical.shader = SHADER
	vertical.render_priority = 4
	vertical.set_shader_parameter("rising", true)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	for index in SLOT_COUNT:
		var cue := Cue.new()
		cue.name = "Cue%02d" % index
		add_child(cue)
		cue.form = _surface(cue, "Model", geometry)
		cue.stamp = _surface(cue, "Texture", sprite)
		cue.stamp.mesh = quad
		cue.rise = _surface(cue, "UpwardWave", vertical)
		cue.hide()
		_pool.append(cue)
	_particles = Drops.new()
	_particles.name = "MusicalParticles"
	add_child(_particles)
	_ink_paint = ShaderMaterial.new()
	_ink_paint.shader = INK_SPLASH
	_ink_paint.render_priority = 8
	_ink_stamp = _surface(self, "ChorusSplash", _ink_paint)
	_ink_stamp.mesh = quad
	_ink_stamp.hide()
	set_process(false)


func _surface(host: Node3D, label: String, material: ShaderMaterial) -> MeshInstance3D:
	var surface := MeshInstance3D.new()
	surface.name = label
	surface.material_override = material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.extra_cull_margin = 0.5
	host.add_child(surface)
	return surface


func strike(role: String, contact: Vector3, yaw: float, color: Color, force: float, hit: int,
		timbre := ConcertTimbre.UNKNOWN, combo := 0) -> void:
	if hit == Hit.MISS:
		return
	var shape: int = TRACK_SHAPE[role]
	var cue := _claim(hit, shape)
	if cue == null:
		return
	var power := clampf(force, 0.3, 1.0)
	var landed := hit != Hit.FREE
	var perfect := hit == Hit.PERFECT
	var pigment := color.lerp(TINT[shape], 0.50)
	if perfect:
		pigment = pigment.lerp(Color("fff4c8"), 0.15)
	_motion *= -1.0
	cue.flip = _motion
	cue.yaw = yaw
	cue.timbre = ConcertTimbre.fallback(role) if timbre == ConcertTimbre.UNKNOWN else timbre
	cue.streak = clampf(float(combo) / 24.0, 0.0, 1.0) if landed else 0.0
	cue.gain = lerpf(0.40, 0.84, power) * (1.0 if perfect else 0.74) * (1.0 + cue.streak * 0.18)
	cue.width = lerpf(0.55, 0.91, power) * (1.0 if perfect else 0.78)
	cue.life = float(LIFE[shape]) * (0.77 + cue.timbre.z * 0.38)
	cue.life *= 1.0 if perfect else (0.80 if landed else 0.48)
	_prepare(cue, contact, shape, pigment, hit)
	cue.form.visible = landed
	cue.rise.visible = landed
	cue.rise.mesh = _columns[shape]
	cue.stamp.show()
	cue.stamp.set_instance_shader_parameter("atlas_region", ATLAS_REGION[shape])
	_animate(cue, get_viewport().get_camera_3d())
	var count := 2 if not landed else int(3.0 + power * 3.0 + cue.timbre.y * 3.0 + cue.streak * 3.0)
	_particles.emit_sparks(contact, pigment, count, power * (1.0 if landed else 0.68), shape, yaw, cue.timbre)


func ink_burst(contact: Vector3) -> void:
	_splash_position = contact
	_splash_t = 0.0
	_ink_stamp.show()
	_update_splash(get_viewport().get_camera_3d())
	_particles.emit_ink(contact)
	set_process(true)


func accent(color: Color) -> void:
	for current in _pool:
		if current.visible and current.shape == Shape.ACCENT:
			current.hide()
			break
	var cue := _claim(3, Shape.ACCENT)
	if cue == null:
		return
	cue.yaw = 0.0
	cue.flip = 1.0
	cue.gain = 1.0
	cue.width = 0.80
	cue.timbre = Vector3(0.47, 0.5, 0.35)
	cue.streak = 0.0
	cue.life = float(LIFE[Shape.ACCENT])
	_prepare(cue, Vector3(-0.37, 0.045, -1.55), Shape.ACCENT, color, 3)
	cue.form.show()
	cue.rise.hide()
	cue.stamp.hide()
	_animate(cue, null)


func _claim(rank: int, shape: int) -> Cue:
	var empty: Cue
	var replacement: Cue
	var same: Cue
	var same_count := 0
	var same_age := -1.0
	var oldest := -1.0
	for cue in _pool:
		if not cue.visible:
			if empty == null:
				empty = cue
			continue
		var progress := cue.age / cue.life
		if cue.shape == shape:
			same_count += 1
			if cue.rank <= rank and progress > same_age:
				same_age = progress
				same = cue
		if cue.rank <= rank and progress > oldest:
			oldest = progress
			replacement = cue
	if same_count >= MAX_PER_INSTRUMENT:
		return same
	return empty if empty != null else replacement


func _prepare(cue: Cue, where: Vector3, shape: int, color: Color, rank: int) -> void:
	cue.age = 0.0
	cue.shape = shape
	cue.rank = rank
	cue.global_position = where
	cue.form.mesh = _forms[shape]
	cue.form.set_instance_shader_parameter("tint", color)
	cue.stamp.set_instance_shader_parameter("tint", color)
	cue.rise.set_instance_shader_parameter("tint", color)
	var voice := Vector4(shape, cue.timbre.x, cue.timbre.y, cue.streak)
	cue.form.set_instance_shader_parameter("voice", voice)
	cue.rise.set_instance_shader_parameter("voice", voice)
	cue.show()
	set_process(true)


func clear() -> void:
	for cue in _pool:
		cue.hide()
	_motion = 1.0
	_splash_t = INF
	_ink_stamp.hide()
	_particles.clear()
	set_process(false)


func _process(dt: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var running := false
	if _splash_t < INF:
		_splash_t += dt
		if _splash_t >= SPLASH_LIFE:
			_splash_t = INF
			_ink_stamp.hide()
		else:
			_update_splash(camera)
			running = true
	for cue in _pool:
		if not cue.visible:
			continue
		cue.age += dt
		if cue.age >= cue.life:
			cue.hide()
			continue
		_animate(cue, camera)
		running = true
	set_process(running)


func _update_splash(camera: Camera3D) -> void:
	var t := _splash_t / SPLASH_LIFE
	var spread := 0.43 + 1.82 * (1.0 - exp(-t * 9.0))
	var facing := _face(camera, _splash_position)
	_ink_stamp.global_position = _splash_position + facing.z * 0.08 + Vector3.UP * (0.14 + t * 0.40)
	_ink_stamp.global_basis = facing * Basis.from_scale(Vector3(spread * 1.08, spread, 1.0))
	_ink_paint.set_shader_parameter("age", t)


func _face(camera: Camera3D, where: Vector3) -> Basis:
	if camera != null:
		var eye := camera.global_position - where
		if eye.length_squared() > 0.001:
			return Basis.looking_at(-eye.normalized())
	return Basis.IDENTITY


func _animate(cue: Cue, camera: Camera3D) -> void:
	var t := cue.age / cue.life
	var travel := 1.0 - pow(1.0 - t, 2.35)
	var fade := 1.0 - smoothstep(0.40, 1.0, t)
	var light := (0.54 + 0.64 * exp(-t * 4.0)) * cue.gain
	var scale_shape := Vector3.ONE
	var motion := Vector3.ZERO
	var angles := Vector3(0.0, cue.yaw, 0.0)
	match cue.shape:
		Shape.GUITAR:
			angles.x = -0.18 + 0.13 * cue.flip
			angles.z = 0.09 + 0.11 * travel
			scale_shape = Vector3(1.14, 0.81, 0.83)
		Shape.BASS:
			scale_shape = Vector3(1.04, 0.66, 0.76)
			motion.y = -travel * 0.24
		Shape.KEYS:
			angles.x = -0.25
			scale_shape = Vector3(0.94, 0.69, 0.61)
		Shape.DRUMS:
			angles.x = -0.30
			angles.z = cue.flip * 0.09
			scale_shape = Vector3(0.68 + cue.timbre.x * 0.20, 0.55, 0.70)
		Shape.ACCENT:
			scale_shape = Vector3(4.9, 0.6, 3.21)
			fade *= smoothstep(0.0, 0.17, t) * 0.29
	cue.form.position = motion
	cue.form.scale = scale_shape * cue.width
	cue.form.rotation = angles
	var sector := 1.0 if cue.shape in [Shape.GUITAR, Shape.BASS, Shape.KEYS] else 0.0
	var crests: float = CRESTS[cue.shape] * (0.83 + cue.timbre.y * 0.63 + cue.streak * 0.18)
	cue.form.set_instance_shader_parameter("wave", Vector4(t, crests, PRESSURE[cue.shape] * (0.6 + cue.timbre.y), sector))
	cue.form.set_instance_shader_parameter("envelope", Vector2(fade * 0.62, light))
	if cue.rise.visible:
		var rise_t := minf(1.0, t * 1.17)
		var rise_width: Vector3 = RISE_SCALE[cue.shape] * cue.width
		cue.rise.scale = rise_width * (0.77 + travel * 0.20 + cue.timbre.y * 0.10)
		cue.rise.rotation = Vector3(0.08 * cue.flip, cue.yaw + cue.flip * 0.18, -0.19 * cue.flip)
		cue.rise.set_instance_shader_parameter("wave", Vector4(rise_t, crests * 0.67, 0.0, 1.0))
		cue.rise.set_instance_shader_parameter("envelope", Vector2(fade * 0.43, light))
	if not cue.stamp.visible:
		return
	var size: Vector2 = STAMP_SCALE[cue.shape] * lerpf(0.32, 1.21, travel) * cue.width
	var facing := _face(camera, cue.global_position)
	cue.stamp.position = facing.z * 0.09 + motion * 0.31 + Vector3(0.0, 0.045, 0.0)
	cue.stamp.global_basis = facing * Basis(Vector3.BACK, angles.z * 0.32) * Basis.from_scale(Vector3(size.x, size.y, 1.0))
	var opacity := (1.0 - smoothstep(0.11, 0.73, t)) * (0.35 if cue.form.visible else 0.39)
	cue.stamp.set_instance_shader_parameter("envelope", Vector2(opacity, light))
