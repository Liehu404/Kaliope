extends RefCounted
## The tessellated meshes all use UV.y as distance from the instrument.

enum Form { GUITAR, BASS, KEYS, DRUMS, ACCENT }


static func surface(form: Form) -> ArrayMesh:
	return _sheet(form, false)


static func column(form: Form) -> ArrayMesh:
	return _sheet(form, true)


static func _sheet(form: Form, upward: bool) -> ArrayMesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var width := 36 if upward else 64
	const LENGTH := 22
	for i in width:
		var left := float(i) / width
		var right := float(i + 1) / width
		for j in LENGTH:
			var low := float(j) / LENGTH
			var high := float(j + 1) / LENGTH
			_point(mesh, left, low, form, upward)
			_point(mesh, left, high, form, upward)
			_point(mesh, right, high, form, upward)
			_point(mesh, left, low, form, upward)
			_point(mesh, right, high, form, upward)
			_point(mesh, right, low, form, upward)
	mesh.index()
	return mesh.commit()


static func _point(mesh: SurfaceTool, u: float, distance: float, form: Form, upward: bool) -> void:
	mesh.set_uv(Vector2(u, distance))
	if upward:
		mesh.add_vertex(_rise(u, distance, form))
		return

	var width := u - 0.5
	match form:
		Form.GUITAR:
			mesh.add_vertex(Vector3(distance, distance * 0.23 + absf(width) * 0.10,
				width * (0.24 + distance * 0.42) + distance * 0.20))
		Form.KEYS:
			mesh.add_vertex(Vector3(width * (0.33 + distance * 0.95), distance * 0.26, distance))
		_:
			var angle := (u * 2.76 + 0.14) if form == Form.BASS else u * TAU
			mesh.add_vertex(Vector3(cos(angle), 0.0, sin(angle)) * distance)


static func _rise(u: float, height: float, form: Form) -> Vector3:
	match form:
		Form.GUITAR:
			return Vector3((u - 0.5) * (0.15 + height * 0.30) + height * 0.52, height,
				sin(u * TAU) * 0.072)
		Form.KEYS:
			return Vector3((u - 0.5) * (1.14 + height * 0.12), height, 0.08 + height * 0.14)
		_:
			var turn := u * (TAU * 0.53) + 0.37 + height * 0.4
			var radius := 0.19 + height * (0.25 if form == Form.BASS else 0.54)
			return Vector3(cos(turn) * radius, height, sin(turn) * radius)
