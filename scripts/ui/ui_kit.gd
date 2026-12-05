@tool
class_name UiKit
extends RefCounted
## 共享界面用色和谱面图形。深浅变化来自这三种墨色的混合和透明度。

const INK := Color("151619")
const PAPER := Color("F1EDE1")
const ACID := Color("E0F357")

const RADIUS_L := 28
const RADIUS_S := 14

static var _style := StyleBoxFlat.new()


static func cut(r: Rect2, cut_size: float) -> PackedVector2Array:
	var a := r.position
	var b := r.end
	var d := minf(cut_size, minf(r.size.x, r.size.y) * 0.48)
	return PackedVector2Array([a + Vector2(d, 0.0), Vector2(b.x, a.y),
		b - Vector2(0.0, d), b - Vector2(d, 0.0), Vector2(a.x, b.y), a + Vector2(0.0, d)])


static func polygon(ci: CanvasItem, points: PackedVector2Array, fill: Color,
		stroke := Color.TRANSPARENT, width := 1.0) -> void:
	if fill.a > 0.004:
		ci.draw_colored_polygon(points, fill)
	if stroke.a > 0.004:
		points.append(points[0])
		ci.draw_polyline(points, stroke, width, true)


static func tag(ci: CanvasItem, rect: Rect2, fill: Color, chamfer := 10.0,
		stroke := Color.TRANSPARENT, width := 1.0) -> void:
	if rect.size.x >= 1.0 and rect.size.y >= 1.0:
		polygon(ci, cut(rect, chamfer), fill, stroke, width)


static func slashes(ci: CanvasItem, at: Vector2, count: int, step: float, height: float, color: Color) -> void:
	for i in count:
		var p := at + Vector2(i * step, 0.0)
		ci.draw_line(p, p + Vector2(height * 0.47, -height), color, 1.6, true)


## 圆角矩形。radius < 0 表示胶囊。
static func box(ci: CanvasItem, r: Rect2, fill: Color, radius := -1.0,
		border := Color(0, 0, 0, 0), border_w := 0) -> void:
	if r.size.x < 1.0 or r.size.y < 1.0:
		return
	var limit := int(minf(r.size.x, r.size.y) * 0.5)
	var rad := limit if radius < 0.0 else mini(int(radius), limit)
	_style.bg_color = fill
	_style.set_corner_radius_all(rad)
	_style.set_border_width_all(border_w)
	_style.border_color = border
	_style.anti_aliasing = true
	_style.corner_detail = 10
	ci.draw_style_box(_style, r)


static func disc(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	if r > 0.2:
		ci.draw_circle(c, r, col, true, -1.0, true)


static func ring(ci: CanvasItem, c: Vector2, r: float, col: Color, w := 2.0) -> void:
	if r > 0.5 and col.a > 0.004:
		ci.draw_arc(c, r, 0.0, TAU, maxi(28, int(r * 1.4)), col, w, true)


## 圆角菱形，d 是对角线的一半。做法是把圆角方块转 45 度，边缘和圆角都是抗锯齿的。
static func diamond(ci: CanvasItem, c: Vector2, d: float, fill: Color,
		border := Color(0, 0, 0, 0), border_w := 0) -> void:
	var s := d * 1.4142
	ci.draw_set_transform(c, PI * 0.25, Vector2.ONE)
	box(ci, Rect2(Vector2(-s, -s) * 0.5, Vector2(s, s)), fill, s * 0.24, border, border_w)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 文字。align：0 左对齐，1 居中，2 右对齐；pos.y 是文字的垂直中线。返回文字宽度。
static func text(ci: CanvasItem, font: Font, msg: String, pos: Vector2, size: int, col: Color,
		align := 0, dy := 0.0) -> float:
	if col.a < 0.01 or size < 4:
		return 0.0
	var w := font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x - (w * 0.5 if align == 1 else (w if align == 2 else 0.0))
	var y := pos.y - font.get_height(size) * 0.5 + font.get_ascent(size) + dy
	ci.draw_string(font, Vector2(x, y), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return w


static func width(font: Font, msg: String, size: int) -> float:
	return font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## 键帽：圆角小块里写按键名，用来表示"按哪个键"。返回键帽宽度。
static func keycap(ci: CanvasItem, font: Font, label: String, left_center: Vector2, size: int,
		fill: Color, ink: Color, border := Color(0, 0, 0, 0)) -> float:
	var w := width(font, label, size) + size * 1.1
	var h := size * 1.75
	box(ci, Rect2(left_center - Vector2(0, h * 0.5), Vector2(w, h)), fill, h * 0.5, border, 1 if border.a > 0.0 else 0)
	text(ci, font, label, left_center + Vector2(w * 0.5, 0), size, ink, 1)
	return w


static func fade(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * clampf(a, 0.0, 1.0))
