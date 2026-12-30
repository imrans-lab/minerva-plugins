extends "board_figure.gd"
## A line that can hold on to shapes and texts at its ends.
##
## It keeps the ids of what it holds, not places: `follow` finds the places again
## whenever something has moved, also by Undo.

const ArrowRoute = preload("arrow_route.gd")
const BoardArrow = preload("board_arrow.gd")

enum Heads { NONE, END, BOTH }

const HEAD_LENGTH: float = 10.0
const HEAD_ANGLE: float = 0.45
## Space between an arrow head and what it points at, in screen pixels.
const GAP: float = 5.0

var heads: Heads = Heads.END
var route: ArrowRoute.Kind = ArrowRoute.Kind.CORNERS
## What its two ends hold; 0 is nothing.
var held: Array[int] = [0, 0]
## The connection point each end holds, or NOWHERE for the best side of the shape.
var spots_held: Array[Vector2] = [NOWHERE, NOWHERE]
## Where they are.
var ends: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]

## Whether each end really holds something now: what it held may have been deleted.
var _holds: Array[bool] = [false, false]
var _change: Transform2D = Transform2D.IDENTITY
var _path: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO])


func kind() -> String:
	return "arrow"


func upright_box() -> Rect2:
	var line := Rect2(_path[0], Vector2.ZERO)
	for place: Vector2 in _path:
		line = line.expand(place)
	line = line.grow(line_width() * 0.5 + _head_length() * 0.5)
	return line.merge(label_box()) if text != "" else line


func is_at(place: Vector2, reach: float) -> bool:
	return _is_label_at(place, reach) or _is_line_at(_path, place, place, reach)


func is_touched_by(from: Vector2, to: Vector2, radius: float) -> bool:
	return _is_line_at(_path, from, to, radius) or _is_label_at(to, radius)


func copy(change: Transform2D, alpha: float) -> BoardItem:
	var other := BoardArrow.new()
	other.heads = heads
	other.route = route
	other.held = held.duplicate()
	other.spots_held = spots_held.duplicate()
	for i: int in 2:
		other.ends[i] = ends[i] if _holds[i] else change * ends[i]
	other._path = change * _path
	return _copy_figure(other, change, alpha)


## Ends that hold something stay with it.
func preview(change: Transform2D) -> void:
	_change = change


func shown_end(which: int) -> Vector2:
	return _path[0] if which == 0 else _path[-1]


## Half way along the line.
func label_place() -> Vector2:
	var left := _length() * 0.5
	for i: int in range(1, _path.size()):
		var step := _path[i - 1].distance_to(_path[i])
		if step >= left and step > 0.0:
			return _path[i - 1].lerp(_path[i], left / step)
		left -= step
	return _path[-1]


## Finds the ends again. `things` has everything one can hold, by id.
func follow(things: Dictionary) -> void:
	var here := (get_parent() as Node2D).position
	var boxes: Array[Rect2] = [Rect2(), Rect2()]
	# How far each thing is turned; its box is upright.
	var angles: Array[float] = [0.0, 0.0]
	var aims: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
	for i: int in 2:
		var thing: BoardItem = things.get(held[i])
		_holds[i] = thing != null
		if thing == null:
			aims[i] = _change * ends[i]
			continue
		boxes[i] = changed_box(thing.transform, thing.upright_box())
		angles[i] = thing.transform.get_rotation()
		boxes[i].position += (thing.get_parent() as Node2D).position - here
		aims[i] = boxes[i].get_center()
		if spots_held[i] != NOWHERE:
			aims[i] = turn_around(aims[i], angles[i]) * thing.place_of(spots_held[i], boxes[i])
	var ways: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
	for i: int in 2:
		var other := aims[1 - i]
		if not _holds[i]:
			ways[i] = Vector2(signf(other.x - aims[i].x), 0.0)
			if absf(other.y - aims[i].y) > absf(other.x - aims[i].x) and route != ArrowRoute.Kind.CURVE or ways[i].x == 0.0:
				ways[i] = Vector2(0.0, 1.0 if other.y >= aims[i].y else -1.0)
			continue
		var thing: BoardItem = things[held[i]]
		var turned := turn_around(boxes[i].get_center(), angles[i])
		if spots_held[i] != NOWHERE:
			ways[i] = thing.way_from(spots_held[i])
		else:
			var has_head := heads == Heads.BOTH or heads == Heads.END and i == 1
			var around := boxes[i].grow(GAP * unit if has_head else 0.0)
			if route == ArrowRoute.Kind.STRAIGHT:
				aims[i] = turned * thing.edge_toward(around, turned.affine_inverse() * other)
			else:
				var side := thing.side_toward(boxes[i], turned.affine_inverse() * other, route == ArrowRoute.Kind.CURVE)
				aims[i] = turned * thing.place_of(side, around)
				ways[i] = thing.way_from(side)
		ways[i] = ways[i].rotated(angles[i])
		if route == ArrowRoute.Kind.CORNERS:
			ways[i] = (Vector2(signf(ways[i].x), 0.0) if absf(ways[i].x) >= absf(ways[i].y)
				else Vector2(0.0, signf(ways[i].y)))
		ends[i] = aims[i]
	var now := ArrowRoute.between(route, aims[0], ways[0], aims[1], ways[1], unit)
	if now != _path:
		_path = now
		queue_redraw()


func _length() -> float:
	var length := 0.0
	for i: int in range(1, _path.size()):
		length += _path[i - 1].distance_to(_path[i])
	return length


func _head_length() -> float:
	return minf((HEAD_LENGTH + thickness * 2.5) * unit, _length() * 0.4)


func _draw_lines() -> void:
	if _length() < 0.001:
		return
	if text == "" or not _label.visible:
		_draw_line(_path)
	else:
		# The line leaves room for its text.
		var room := label_box().grow(4.0 * unit)
		var corners := PackedVector2Array([room.position, Vector2(room.end.x, room.position.y),
			room.end, Vector2(room.position.x, room.end.y)])
		for part: PackedVector2Array in Geometry2D.clip_polyline_with_polygon(_path, corners):
			_draw_line(part)
	if heads != Heads.NONE:
		_draw_head(_path[-1], _path[-2])
	if heads == Heads.BOTH:
		_draw_head(_path[0], _path[1])


func _draw_head(tip: Vector2, before: Vector2) -> void:
	var back := (before - tip).normalized() * _head_length()
	_draw_line([tip + back.rotated(HEAD_ANGLE), tip, tip + back.rotated(-HEAD_ANGLE)])
