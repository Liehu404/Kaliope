@tool
extends MeshInstance3D
## Tailored cloth panel with a pinned waist and free hem. It samples the final
## skeleton pose, then solves length constraints and body collisions in world space.

const PANELS := 24
const ROWS := 7
const COLUMNS := PANELS * 2
const STEP := 1.0 / 60.0
const PASSES := 4
const CENTER := Vector3(0.006, 0.157, 0.034)
const TORSO_RADII := Vector3(0.401, 0.365, 0.403)
const JOINTS := ["ThighR", "ShinR", "FootR", "ThighL", "ShinL", "FootL"]

@export_range(0.1, 1.5) var gravity_scale := 0.78
@export_range(0.0, 15.0) var damping := 5.0

var _rig: Skeleton3D
var _hips := -1
var _bones := PackedInt32Array()
var _rest := PackedVector3Array()
var _points := PackedVector3Array()
var _old_points := PackedVector3Array()
var _render_points := PackedVector3Array()
var _from := PackedInt32Array()
var _to := PackedInt32Array()
var _rest_length := PackedFloat32Array()
var _stiffness := PackedFloat32Array()
var _indices := PackedInt32Array()
var _uv := PackedVector2Array()
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _surface := ArrayMesh.new()
var _previous_hip := Transform3D.IDENTITY
var _previous_legs := PackedVector3Array()
var _lag := 0.0
var _last_frame := -1


func _ready() -> void:
	_rig = get_parent() as Skeleton3D
	_hips = _rig.find_bone("Hips")
	for joint: String in JOINTS:
		_bones.append(_rig.find_bone(joint))
	_build_pattern()
	mesh = _surface
	var modifier := _rig.get_node("IK") as SkeletonModifier3D
	modifier.modification_processed.connect(_on_pose)
	_on_pose()
	_last_frame = -1


func _build_pattern() -> void:
	var hip_rest := _rig.get_bone_global_rest(_hips).origin
	for row in ROWS:
		var drop := float(row) / float(ROWS - 1)
		for col in PANELS:
			var angle := TAU * col / PANELS
			var pleat := cos(angle * 8.0) * 0.034 * pow(drop, 1.52)
			var x := sin(angle) * (0.391 + 0.106 * drop + pleat)
			var z := 0.009 + cos(angle) * (0.386 + 0.044 * drop + pleat)
			var hem := drop * drop * (cos(angle * 8.0) * 0.010 + cos(angle) * 0.014)
			_rest.append(Vector3(x, 0.677 - 0.354 * drop + hem, z) - hip_rest)
	for row in ROWS:
		for col in PANELS:
			var i := _point_index(row, col)
			_add_link(i, _point_index(row, col + 1), 0.93)
			_add_link(i, _point_index(row, col + 2), 0.25)
			if row + 1 < ROWS:
				_add_link(i, _point_index(row + 1, col), 0.99)
				_add_link(i, _point_index(row + 1, col + 1), 0.58)
				_add_link(i, _point_index(row + 1, col - 1), 0.58)
			if row + 2 < ROWS:
				_add_link(i, _point_index(row + 2, col), 0.35)
		for col in COLUMNS + 1:
			_uv.append(Vector2(float(col) / COLUMNS, float(row) / (ROWS - 1)))
			if row + 1 < ROWS and col < COLUMNS:
				var j := row * (COLUMNS + 1) + col
				var below := j + COLUMNS + 1
				_indices.append_array([j, j + 1, below, j + 1, below + 1, below])
	# The outer edge clears the silhouette. The binding turns inward to meet
	# the body and close the opening when the camera looks down into the skirt.
	for col in COLUMNS + 1:
		var inside := _uv.size()
		_uv.append(Vector2(float(col) / COLUMNS, 0.055))
		if col < COLUMNS:
			_indices.append_array([col, inside, col + 1, col + 1, inside, inside + 1])
	_points.resize(_rest.size())
	_old_points.resize(_rest.size())
	_render_points.resize(_rest.size())
	_vertices.resize(_uv.size())
	_normals.resize(_uv.size())


func _point_index(row: int, col: int) -> int:
	return row * PANELS + posmod(col, PANELS)


func _add_link(a: int, b: int, strength: float) -> void:
	if a < PANELS and b < PANELS:
		return
	_from.append(a)
	_to.append(b)
	_rest_length.append(_rest[a].distance_to(_rest[b]))
	_stiffness.append(strength)


func _on_pose() -> void:
	var frame := Engine.get_process_frames()
	if frame == _last_frame:
		return
	_last_frame = frame
	var hip := _rig.global_transform * _rig.get_bone_global_pose(_hips)
	var legs := PackedVector3Array()
	for bone in _bones:
		legs.append(_rig.to_global(_rig.get_bone_global_pose(bone).origin))
	var dt := get_process_delta_time()
	if _previous_legs.is_empty() or dt > 0.09 or hip.origin.distance_to(_previous_hip.origin) > 0.65 or Engine.is_editor_hint():
		for i in _rest.size():
			_points[i] = hip * _rest[i]
			_old_points[i] = _points[i]
		_lag = 0.0
	elif dt > 0.0:
		var clock := STEP - _lag
		_lag += dt
		var leg_step := PackedVector3Array()
		leg_step.resize(legs.size())
		while _lag + 0.000001 >= STEP:
			var t := clampf(clock / dt, 0.0, 1.0)
			for j in legs.size():
				leg_step[j] = _previous_legs[j].lerp(legs[j], t)
			_step(_previous_hip.interpolate_with(hip, t), leg_step)
			_lag = maxf(0.0, _lag - STEP)
			clock += STEP
	_previous_hip = hip
	_previous_legs = legs
	_draw_panel(hip)


func _step(hip: Transform3D, legs: PackedVector3Array) -> void:
	var retain := exp(-damping * STEP)
	var gravity := Vector3.DOWN * (9.81 * gravity_scale * STEP * STEP)
	for i in PANELS:
		_points[i] = hip * _rest[i]
	for i in range(PANELS, _points.size()):
		var p := _points[i]
		var pattern := hip * _rest[i]
		# Weak fabric memory preserves the flare and stitched pleats. Velocity,
		# gravity and the pinned waist still drive the larger cloth movement.
		var recover := (pattern - p) * (30.0 * STEP * STEP)
		_points[i] = p + (p - _old_points[i]) * retain + gravity + recover
		_old_points[i] = p
	var inverse := hip.affine_inverse()
	for _pass in PASSES:
		_solve_lengths()
		for i in range(PANELS, _points.size()):
			var p := _keep_out_of_torso(_points[i], hip, inverse)
			p = _keep_out_of_leg(p, legs[0], legs[1], 0.128, 0.093)
			p = _keep_out_of_leg(p, legs[1], legs[2], 0.093, 0.052)
			p = _keep_out_of_leg(p, legs[3], legs[4], 0.128, 0.093)
			p = _keep_out_of_leg(p, legs[4], legs[5], 0.093, 0.052)
			_points[i] = p


func _solve_lengths() -> void:
	for link in _from.size():
		var a := _from[link]
		var b := _to[link]
		var delta := _points[b] - _points[a]
		var n := delta.length()
		var correction := delta * (_stiffness[link] * (n - _rest_length[link]) / maxf(n, 0.00001))
		if a < PANELS:
			_points[b] -= correction
		else:
			_points[a] += correction * 0.5
			_points[b] -= correction * 0.5


func _keep_out_of_torso(p: Vector3, hip: Transform3D, inverse: Transform3D) -> Vector3:
	var local := inverse * p - CENTER
	var ellipse := Vector2(local.x / TORSO_RADII.x, local.z / TORSO_RADII.z)
	var limits := 1.0 - pow(local.y / TORSO_RADII.y, 2.0)
	var distance := ellipse.length_squared()
	if distance >= limits or distance < 0.000001:
		return p
	ellipse *= sqrt(limits / distance)
	return hip * (CENTER + Vector3(ellipse.x * TORSO_RADII.x, local.y, ellipse.y * TORSO_RADII.z))


func _keep_out_of_leg(p: Vector3, hip: Vector3, knee: Vector3, top: float, bottom: float) -> Vector3:
	# The skirt ends at the knee. Taper each leg collider to the sculpt.
	var axis := knee - hip
	var t := clampf((p - hip).dot(axis) / maxf(axis.length_squared(), 0.00001), 0.0, 1.0)
	var center := hip + axis * t
	var away := p - center
	var clearance := lerpf(top, bottom, t)
	var distance := away.length_squared()
	if distance < clearance * clearance and distance > 0.000001:
		return center + away * (clearance / sqrt(distance))
	return p


func _draw_panel(hip: Transform3D) -> void:
	var inverse := global_transform.affine_inverse()
	var t := clampf(_lag / STEP, 0.0, 1.0)
	for i in PANELS:
		_points[i] = hip * _rest[i]
		_render_points[i] = inverse * _points[i]
	for i in range(PANELS, _points.size()):
		_render_points[i] = inverse * _old_points[i].lerp(_points[i], t)
	# Render halfway between particles with a cubic curve. The denser
	# silhouette needs no additional particles or constraints.
	for row in ROWS:
		for col in PANELS:
			var i := row * (COLUMNS + 1) + col * 2
			var a := _render_points[_point_index(row, col)]
			var b := _render_points[_point_index(row, col + 1)]
			_vertices[i] = a
			_vertices[i + 1] = a.cubic_interpolate(b,
				_render_points[_point_index(row, col - 1)],
				_render_points[_point_index(row, col + 2)], 0.5)
		var start := row * (COLUMNS + 1)
		_vertices[start + COLUMNS] = _vertices[start]
	for row in ROWS:
		var start := row * (COLUMNS + 1)
		var above := maxi(0, row - 1) * (COLUMNS + 1)
		var below := mini(ROWS - 1, row + 1) * (COLUMNS + 1)
		for col in COLUMNS + 1:
			var across := _vertices[start + posmod(col + 1, COLUMNS)] - _vertices[start + posmod(col - 1, COLUMNS)]
			var down := _vertices[below + col] - _vertices[above + col]
			_normals[start + col] = down.cross(across).normalized()
	var up := (inverse.basis * hip.basis.y).normalized()
	var center := inverse * (hip * Vector3(0.006, 0.0, CENTER.z))
	for col in COLUMNS + 1:
		var rim_index := ROWS * (COLUMNS + 1) + col
		var outward := _vertices[col] - center
		outward = (outward - outward.dot(up) * up).normalized()
		_vertices[rim_index] = _vertices[col] - outward * 0.027 - up * 0.003
		_normals[rim_index] = up
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_INDEX] = _indices
	_surface.clear_surfaces()
	_surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
