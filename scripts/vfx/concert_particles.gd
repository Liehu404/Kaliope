extends MultiMeshInstance3D
## One depth-tested draw batch for musical sparks and the downbeat's heavy ink droplets.

const CAPACITY := 352
const PARTICLES := preload("res://shaders/concert_particle.gdshader")
const Meshes := preload("res://scripts/vfx/concert_meshes.gd")
const INK_COUNT := 72


class Droplet:
	var origin: Vector3
	var velocity: Vector3
	var tint: Color
	var age := 0.0
	var size: float
	var life: float
	var seed: float
	var ink: bool
	var style := 0


var _drops: Array[Droplet] = []


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var stream := MultiMesh.new()
	stream.transform_format = MultiMesh.TRANSFORM_3D
	stream.use_colors = true
	stream.use_custom_data = true
	stream.mesh = quad
	stream.instance_count = CAPACITY
	stream.visible_instance_count = 0
	stream.custom_aabb = AABB(Vector3(-13.0, 0.0, -11.0), Vector3(26.0, 8.0, 22.0))
	multimesh = stream
	var paint := ShaderMaterial.new()
	paint.shader = PARTICLES
	paint.render_priority = 9
	material_override = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_process(false)


func emit_ink(where: Vector3) -> void:
	for i in INK_COUNT:
		var drop := _add(where, Color.WHITE, true)
		var az := randf_range(0.0, TAU)
		var outward := randf_range(0.42, 3.9)
		drop.velocity = Vector3(cos(az) * outward, randf_range(1.15, 4.75), sin(az) * outward * 0.83)
		drop.size = lerpf(0.026, 0.14, pow(randf(), 2.6))
		drop.life = randf_range(0.45, 0.90)


func emit_sparks(where: Vector3, tint: Color, count: int, power: float, style: int, yaw: float, timbre: Vector3) -> void:
	var facing := Basis(Vector3.UP, yaw)
	for i in mini(count, CAPACITY - _drops.size()):
		var drop := _add(where, tint, false)
		drop.style = style
		var az := randf_range(0.0, TAU)
		var drift := Vector3.ZERO
		drop.size = randf_range(0.024, 0.047) * (0.65 + power * 0.35)
		match style:
			Meshes.Form.GUITAR:
				drift = Vector3(randf_range(0.65, 1.75), randf_range(0.69, 1.45 + timbre.y), randf_range(-0.22, 0.31))
				drop.life = randf_range(0.23, 0.38)
			Meshes.Form.BASS:
				drift = Vector3(cos(az) * 0.63, randf_range(0.43, 0.87) * (0.80 + timbre.x), sin(az) * 0.46)
				drop.life = randf_range(0.32, 0.54) + timbre.z * 0.10
			Meshes.Form.KEYS:
				var column := float(posmod(i, 3) - 1)
				drop.origin += facing.x * column * 0.19
				drop.age = -float(posmod(i, 3)) * 0.031
				drift = Vector3(column * 0.19, randf_range(0.99, 2.05 + timbre.y), 0.17)
				drop.life = randf_range(0.27, 0.45)
			_:
				drift = Vector3(cos(az) * 1.50, randf_range(0.65, 2.10) * (0.68 + timbre.y), sin(az) * 1.15)
				drop.life = randf_range(0.19, 0.31) + timbre.z * 0.09
		drop.velocity = facing * drift * (0.51 + power * 0.49)


func _add(where: Vector3, tint: Color, ink: bool) -> Droplet:
	if _drops.size() == CAPACITY:
		_drops.pop_front()
	var drop := Droplet.new()
	drop.origin = to_local(where) + Vector3(randf_range(-0.052, 0.052), randf_range(0.0, 0.049), 0.02)
	drop.tint = tint
	drop.seed = randf()
	drop.ink = ink
	_drops.append(drop)
	set_process(true)
	return drop


func clear() -> void:
	_drops.clear()
	multimesh.visible_instance_count = 0
	set_process(false)


func _process(dt: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var view := camera.global_basis.z if camera else Vector3.BACK
	var count := 0
	for i in range(_drops.size() - 1, -1, -1):
		var drop := _drops[i]
		drop.age += dt
		if drop.age < 0.0:
			continue
		if drop.age >= drop.life:
			_drops.remove_at(i)
			continue
		var gravity := 8.9 if drop.ink else (4.7 if drop.style == Meshes.Form.DRUMS else 2.15)
		var velocity := drop.velocity + Vector3.DOWN * gravity * drop.age
		var center := drop.origin + drop.velocity * drop.age + Vector3.DOWN * 0.5 * gravity * drop.age * drop.age
		if center.y <= 0.027:
			_drops.remove_at(i)
			continue
		var aim := velocity - view * view.dot(velocity)
		var up := aim.normalized() if aim.length_squared() > 0.001 else Vector3.UP
		var right := up.cross(view).normalized()
		var elongation := clampf(velocity.length() * 0.31, 0.54, 2.4) + (0.50 if drop.ink else 0.91)
		if not drop.ink and drop.style == Meshes.Form.BASS:
			elongation = 0.92
		var transform := Basis(right * drop.size, up * drop.size * elongation, view)
		multimesh.set_instance_transform(count, Transform3D(transform, center))
		multimesh.set_instance_color(count, drop.tint)
		multimesh.set_instance_custom_data(count, Color(float(drop.ink), drop.age / drop.life, drop.seed, float(drop.style)))
		count += 1
	multimesh.visible_instance_count = count
	set_process(not _drops.is_empty())
