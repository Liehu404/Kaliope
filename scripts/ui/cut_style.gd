@tool
extends StyleBox
## Native control chrome drawn on the control's own CanvasItem.

const UI := preload("res://scripts/ui/ui_kit.gd")

@export var fill := Color.TRANSPARENT
@export var stroke := Color.TRANSPARENT
@export var cut_size := 13.0
@export var rule := false
@export var extend_top := 0.0


func _draw(rid: RID, rect: Rect2) -> void:
	if rect.size.x < 1.0 or rect.size.y < 1.0:
		return
	var points := UI.cut(rect.grow_individual(0.0, extend_top, 0.0, 0.0).grow(-0.6), cut_size)
	if fill.a > 0.0:
		RenderingServer.canvas_item_add_polygon(rid, points, PackedColorArray([fill]))
	if stroke.a <= 0.0:
		return
	if rule:
		RenderingServer.canvas_item_add_line(rid, points[3], points[4], stroke, 1.4, true)
	else:
		points.append(points[0])
		RenderingServer.canvas_item_add_polyline(rid, points, PackedColorArray([stroke]), 1.5, true)
