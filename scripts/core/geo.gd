class_name Geo
extends RefCounted
## 程序几何体：正多边形/星形棱柱、扁环、3D 文字。

static var _cache: Dictionary = {}


## 任意凸多边形挤出。正面朝 +Z，每个面单独法线，所以卡通明暗是硬边。
static func extrude(pts: Array[Vector2], depth: float) -> ArrayMesh:
	var n := pts.size()
	var h := depth * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		st.set_normal(Vector3(0, 0, 1))
		st.add_vertex(Vector3(0, 0, h)); st.add_vertex(Vector3(b.x, b.y, h)); st.add_vertex(Vector3(a.x, a.y, h))
		st.set_normal(Vector3(0, 0, -1))
		st.add_vertex(Vector3(0, 0, -h)); st.add_vertex(Vector3(a.x, a.y, -h)); st.add_vertex(Vector3(b.x, b.y, -h))
		var d := b - a
		st.set_normal(Vector3(d.y, -d.x, 0.0).normalized())
		st.add_vertex(Vector3(a.x, a.y, h)); st.add_vertex(Vector3(b.x, b.y, h)); st.add_vertex(Vector3(b.x, b.y, -h))
		st.add_vertex(Vector3(a.x, a.y, h)); st.add_vertex(Vector3(b.x, b.y, -h)); st.add_vertex(Vector3(a.x, a.y, -h))
	return st.commit()


## sides 边的棱柱，inner < 1 时变成星形（顶点内外交替）。
static func prism(sides: int, r: float, depth: float, inner: float = 1.0, rot: float = 0.0) -> ArrayMesh:
	var key := "p%d_%.2f_%.2f_%.2f_%.2f" % [sides, r, depth, inner, rot]
	if _cache.has(key):
		return _cache[key]
	var star := inner < 0.999
	var n := sides * (2 if star else 1)
	var pts: Array[Vector2] = []
	for i in n:
		var rr := r * inner if (star and i % 2 == 1) else r
		var a := rot + TAU * i / n - PI / 2.0
		pts.append(Vector2(cos(a), sin(a)) * rr)
	var m := extrude(pts, depth)
	_cache[key] = m
	return m


## 平行四边形板：上沿相对下沿向右错开 skew。海报风面板用它。
static func slab(w: float, h: float, depth: float, skew: float = 0.0) -> ArrayMesh:
	var key := "s%.3f_%.3f_%.3f_%.3f" % [w, h, depth, skew]
	if _cache.has(key):
		return _cache[key]
	var s := skew * 0.5
	var pts: Array[Vector2] = [Vector2(-w / 2 - s, -h / 2), Vector2(w / 2 - s, -h / 2),
			Vector2(w / 2 + s, h / 2), Vector2(-w / 2 + s, h / 2)]
	var m := extrude(pts, depth)
	_cache[key] = m
	return m


static func box(sx: float, sy: float, sz: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(sx, sy, sz)
	return b


static func disc(r: float, depth: float) -> ArrayMesh:
	return prism(40, r, depth)


## 玩家形状：圆、三角、方块、菱形、五角星、六边形
static func shape_mesh(shape: String, r: float, depth: float = 0.12) -> ArrayMesh:
	match shape:
		"tri": return prism(3, r * 1.15, depth, 1.0, PI)
		"square": return prism(4, r * 1.25, depth, 1.0, PI / 4.0)
		"diamond": return prism(4, r * 1.3, depth)
		"star": return prism(5, r * 1.25, depth, 0.45, PI)
		"hex": return prism(6, r * 1.05, depth)
		_: return prism(28, r, depth)


## 平放在 XY 平面的扁环（朝 +Z）
static func ring(r_out: float, r_in: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.outer_radius = r_out
	t.inner_radius = r_in
	t.rings = 40
	t.ring_segments = 6
	return t


static func label(parent: Node, text: String, size: float, col: Color, kind: String = "cn",
		pos: Vector3 = Vector3.ZERO, outline: int = 0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = G.font(kind)
	l.font_size = 160
	l.pixel_size = size / 160.0
	l.modulate = col
	l.outline_size = outline
	l.outline_modulate = G.INK
	l.shaded = false
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISABLED
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.position = pos
	parent.add_child(l)
	return l
