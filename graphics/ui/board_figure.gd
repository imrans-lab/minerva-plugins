extends "board_item.gd"
## What shapes and arrows share: a drawn line and a text in the middle.

const BoardCamera = preload("board_camera.gd")
const BoardFigure = preload("board_figure.gd")
const StrokeRibbon = preload("stroke_ribbon.gd")
const TextLook = preload("text_look.gd")

const INK: ShaderMaterial = preload("ink.tres")
const USUAL_THICKNESS: float = 3.0

## Line width in screen pixels at the zoom where it was drawn.
var thickness: float = USUAL_THICKNESS
## Board units per screen pixel at that zoom.
var unit: float = 1.0
var text: String = ""
var letters: float = 28.0
var look: TextLook = TextLook.new()
## The colour of the text; see-through black stands for the colour of the line.
var ink: Color = Color.TRANSPARENT:
	set(value):
		ink = value
		_update_look()

## A node of its own, because the shader of the line would bend the letters.
var _label: Node2D = Node2D.new()
## Likewise the inside; and the line, which fades as one where it crosses itself.
var _inside: Node2D = Node2D.new()
var _line: Node2D = Node2D.new()
var _ribbon: Node2D = Node2D.new()


func _init() -> void:
	super()
	_ribbon.material = INK
	for part: Node2D in [_inside, _line, _label]:
		add_child(part)
	_line.add_child(_ribbon)
	for part: Node2D in [_inside, _line, _ribbon, _label]:
		part.visibility_layer = BoardCamera.SEEN | BoardCamera.FOR_CAMERA
	_inside.draw.connect(_draw_inside)
	_ribbon.draw.connect(_draw_lines)
	_label.draw.connect(_draw_label)


func show_label(on: bool) -> void:
	_label.visible = on
	queue_redraw()


## The middle of the text.
func label_place() -> Vector2:
	return Vector2.ZERO


## The text as it is put on lines.
func laid(a_text: String, _letters: float, _look: TextLook) -> String:
	return a_text


func ink_shown() -> Color:
	return ink if ink != Color.TRANSPARENT else Color(color, 1.0)


func label_box() -> Rect2:
	var laid_out := look.size_of(laid(text, letters, look)) * letters if text != "" else Vector2.ZERO
	return Rect2(label_place() - laid_out * 0.5, laid_out)


func line_width() -> float:
	return thickness * unit


func _copy_figure(to: BoardFigure, change: Transform2D, alpha: float) -> BoardFigure:
	to.color = Color(color, color.a * alpha)
	to.ink = Color(ink_shown(), ink_shown().a * alpha) if alpha < 1.0 else ink
	to.thickness = thickness
	to.unit = unit * change.get_scale().x
	to.text = text
	to.letters = letters * change.get_scale().x
	to.look = look
	return to


## One line through these places; round at its ends and corners.
func _draw_line(places: PackedVector2Array) -> void:
	var ribbon := StrokeRibbon.new()
	for place: Vector2 in places:
		ribbon.add(place, line_width(), 0.0)
	ribbon.finish()
	RenderingServer.canvas_item_add_triangle_array(_ribbon.get_canvas_item(),
		ribbon.indices, ribbon.points, PackedColorArray([Color(color, 1.0)]), ribbon.outward)


func _draw() -> void:
	for part: Node2D in [_inside, _ribbon, _label]:
		part.queue_redraw()


func _draw_inside() -> void:
	pass


## Everything of it that is a line.
func _draw_lines() -> void:
	pass


func _draw_label() -> void:
	var box := label_box()
	_label.draw_set_transform(box.position, 0.0, Vector2.ONE * letters / TextLook.LAYOUT_SIZE)
	look.draw_text(_label, laid(text, letters, look), true)


## Its line, inside and text have colours of their own, so only its strength is set here.
func _update_look() -> void:
	# Godot cannot nest groups, so either the whole figure fades or its line does.
	var line_fades := color.a < 1.0
	_fade_as_one(self, 1.0 if line_fades else fade)
	if _label != null:
		_label.self_modulate = Color(ink_shown(), ink_shown().a * _part_fade())
		_fade_as_one(_line, color.a * fade if line_fades else 1.0)
	queue_redraw()


## How far its parts fade, each by itself.
func _part_fade() -> float:
	return fade if color.a < 1.0 else 1.0


func _is_line_at(places: PackedVector2Array, from: Vector2, to: Vector2, reach: float) -> bool:
	for i: int in range(1, places.size()):
		var nearest := Geometry2D.get_closest_points_between_segments(places[i - 1], places[i], from, to)
		if nearest[0].distance_to(nearest[1]) < reach + line_width() * 0.5:
			return true
	return false


func _is_label_at(place: Vector2, reach: float) -> bool:
	return text != "" and label_box().grow(reach).has_point(place)
