extends Node2D
## Frames on the screen: around what would move, around what is chosen, or the
## frame one drags to choose several.

const BoardItem = preload("board_item.gd")
const BoardShot = preload("board_shot.gd")
const LayerOutline = preload("layer_outline.gd")
const PenLayer = preload("layer.gd")

const CHOSEN: Color = Color("8f8af5")
const HANDLE: float = 10.0
const GAP: float = 5.0
## How far the handle for turning is from the frame.
const TURNER_AWAY: float = 26.0

## Upright; it is drawn turned around its middle by `_angle`.
var _around: Rect2 = Rect2()
var _angle: float = 0.0
var _tint: Color = Color.WHITE
var _title: String = ""
## Places to drag, on the screen.
var _handles: Array[Vector2] = []
## Round handles, of the tail of a speech bubble; the first is its tip.
var _dots: Array[Vector2] = []
var _is_framed: bool = true
## The handle for turning: -1 above the frame, 1 below it, 0 none.
var _turner: float = 0.0
var _is_filled: bool = false
## Thin frames around the single objects.
var _each: Array[PackedVector2Array] = []
var _to_screen: Transform2D = Transform2D.IDENTITY


func show_for(layer: PenLayer, around: Rect2) -> void:
	show_box(around, layer.tint, "Moves: " + layer.title)


func show_box(around: Rect2, tint: Color, title: String) -> void:
	_show(around.grow(GAP), 0.0, tint, title, [], true, 0.0, false, [], Transform2D.IDENTITY)


func show_item(item: BoardItem, title: String) -> void:
	var to_screen := item.get_global_transform_with_canvas()
	_show(BoardItem.changed_box(to_screen, item.upright_box()).grow(GAP), to_screen.get_rotation(),
		CHOSEN, title, [], true, 0.0, false, [], Transform2D.IDENTITY)


## What is chosen, with its handles; `each` is in board units. Objects that can be
## turned have a frame and a round handle, above it (-1) or below it (1); others have 0.
func show_boxes(around: Rect2, angle: float, handles: Array[Vector2], turner: float,
		each: Array[PackedVector2Array], to_screen: Transform2D, dots: Array[Vector2] = []) -> void:
	if dots != _dots:
		_dots = dots
		queue_redraw()
	_show(around.grow(GAP), angle, CHOSEN, "", handles, turner != 0.0, turner, false, each, to_screen)


func show_framing(around: Rect2, each: Array[PackedVector2Array], to_screen: Transform2D) -> void:
	_dots = []
	_show(around, 0.0, CHOSEN, "", [], true, 0.0, true, each, to_screen)


## Where the handle for turning is when this is chosen.
static func turner_of(around: Rect2, angle: float, side: float) -> Vector2:
	var middle := around.get_center()
	return middle + Vector2(0.0, (around.size.y * 0.5 + GAP + TURNER_AWAY) * side).rotated(angle)


func _show(around: Rect2, angle: float, tint: Color, title: String, handles: Array[Vector2], is_framed: bool,
		turner: float, is_filled: bool, each: Array[PackedVector2Array], to_screen: Transform2D) -> void:
	visible = true
	if (around == _around and angle == _angle and tint == _tint and title == _title and handles == _handles
			and is_framed == _is_framed and turner == _turner and is_filled == _is_filled and each == _each
			and to_screen == _to_screen):
		return
	_around = around
	_angle = angle
	_tint = tint
	_title = title
	_handles = handles
	_is_framed = is_framed
	_turner = turner
	_is_filled = is_filled
	_each = each.duplicate()
	_to_screen = to_screen
	queue_redraw()


func _draw() -> void:
	for corners: PackedVector2Array in _each:
		if _each.size() == 1 and not _is_filled:
			break # One object needs no second frame inside the first.
		draw_polyline(_to_screen * corners, Color(_tint, 0.6), 1.0)
	var turned := BoardItem.turn_around(_around.get_center(), _angle)
	draw_set_transform_matrix(turned)
	if _is_filled:
		draw_rect(_around, Color(_tint, 0.12))
	if _is_framed:
		draw_rect(_around, _tint, false, 1.5)
	if _turner != 0.0:
		var side := _around.get_center() + Vector2(0.0, _around.size.y * 0.5 * _turner)
		var turner := side + Vector2(0.0, TURNER_AWAY * _turner)
		draw_line(side, turner, Color(_tint, 0.6), 1.0)
		draw_circle(turner, HANDLE * 0.6, Color("2b2b2b"))
		draw_arc(turner, HANDLE * 0.6, 0.0, TAU, 24, _tint, 1.5, true)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	for place: Vector2 in _handles:
		var corner := Rect2(place - Vector2.ONE * HANDLE * 0.5, Vector2.ONE * HANDLE)
		draw_rect(corner, Color("2b2b2b"))
		draw_rect(corner, _tint, false, 1.5)
	for i: int in _dots.size():
		var radius := HANDLE * (0.75 if i == 0 else 0.5)
		draw_circle(_dots[i], radius + 1.5, Color("2b2b2b"))
		draw_circle(_dots[i], radius, BoardShot.TINT)
	draw_string(ThemeDB.fallback_font, (turned * _around).position - Vector2(0.0, 6.0),
		_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, _tint)
