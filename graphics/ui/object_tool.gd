extends RefCounted
## Chooses, moves, resizes and turns objects, as in Excalidraw: press on one and drag, or
## drag a frame around several. What would move is outlined before the pen touches down.

const BoardArrow = preload("board_arrow.gd")
const BoardBubble = preload("board_bubble.gd")
const BoardFigure = preload("board_figure.gd")
const BoardItem = preload("board_item.gd")
const BoardPose = preload("board_pose.gd")
const BoardShape = preload("board_shape.gd")
const BoardShot = preload("board_shot.gd")
const BoardText = preload("board_text.gd")
const FigureTool = preload("figure_tool.gd")
const LayerOutline = preload("layer_outline.gd")
const ObjectTool = preload("object_tool.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const SpotMarks = preload("spot_marks.gd")

signal edit_wanted(item: BoardItem)
signal chosen_changed

enum Doing { NOTHING, MOVING, RESIZING, FRAMING, BENDING, TURNING, TAILING }

## Distances on the screen.
const REACH: float = 8.0
const DRAG_STARTS: float = 4.0
const HANDLE_REACH: float = 18.0
## Inside the box only this close to its corner resizes, so small things can still be moved.
const HANDLE_REACH_INSIDE: float = 6.0
const DOUBLE_TAP_MS: int = 500
const SMALLEST: float = 0.05
## Turning stops by itself this near to upright, lying and upside down; with Shift it
## goes in steps.
const TURN_CATCH: float = deg_to_rad(3.0)
const TURN_STEP: float = deg_to_rad(15.0)

var chosen: Array[BoardItem] = []
## The bar covers the screen down to here.
var top_edge: float = 0.0

var _board: PenBoard = null
var _hover: LayerOutline = null
var _frame: LayerOutline = null
var _marks: SpotMarks = null
## Frames of the chosen objects on the board, closed, and the box around them all.
var _boxes: Array[PackedVector2Array] = []
var _around: Rect2 = Rect2()
var _doing: Doing = Doing.NOTHING
var _from: Vector2 = Vector2.ZERO
## What stays in its place while resizing or turning, on the board.
var _fixed: Vector2 = Vector2.ZERO
var _moved: bool = false
## The side of the handle for turning: above, or below where the bar would cover it.
var _turner: float = -1.0
## What the drag has done to the chosen objects so far, on the board.
var _change: Transform2D = Transform2D.IDENTITY
var _pressed: BoardItem = null
## The form of the chosen figure before the drag.
var _shape_before: Dictionary = {}
var _ends_before: Array[Vector2] = []
var _held_before: Array[int] = []
var _spots_before: Array[Vector2] = []
## Which end of the chosen arrow is dragged.
var _end: int = 0
## The part of a speech bubble's tail that is dragged.
var _part: BoardBubble.Part = BoardBubble.Part.TIP
var _tapped: BoardItem = null
var _tapped_ms: int = 0
## Chosen before a frame with Shift held; the frame adds to them.
var _kept: Array[BoardItem] = []


func _init(board: PenBoard, hover: LayerOutline, frame: LayerOutline, marks: SpotMarks) -> void:
	_board = board
	_hover = hover
	_frame = frame
	_marks = marks


func is_busy() -> bool:
	return _doing != Doing.NOTHING


## The chosen object when it is just one, otherwise null.
func only() -> BoardItem:
	return chosen[0] if chosen.size() == 1 else null


func choose(items: Array[BoardItem]) -> void:
	chosen = items
	_hover.visible = false
	_boxes.clear()
	for item: BoardItem in chosen:
		var box := item.covers()
		box.position += (item.get_parent() as PenLayer).position
		_around = box if _boxes.is_empty() else _around.merge(box)
		var upright := item.upright_box()
		_boxes.append(Transform2D(0.0, (item.get_parent() as PenLayer).position) * item.turn()
			* PackedVector2Array([upright.position, Vector2(upright.end.x, upright.position.y), upright.end,
				Vector2(upright.position.x, upright.end.y), upright.position]))
	var layers: Dictionary = {}
	for item: BoardItem in chosen:
		layers[item.get_parent()] = true
	# Not while framing: the layer in use would change with every object on the way.
	if _doing != Doing.FRAMING and layers.size() == 1 and layers.keys()[0] != _board.active:
		_board.choose(layers.keys()[0])
	refresh()
	chosen_changed.emit()


func choose_one(item: BoardItem) -> void:
	var items: Array[BoardItem] = []
	if item != null:
		items.append(item)
	choose(items)


## Keeps the frame on the chosen objects; drops those that are gone or locked.
func refresh() -> void:
	var left: Array[BoardItem] = []
	for i: int in chosen.size():
		if (is_instance_valid(chosen[i]) and chosen[i].is_inside_tree()
				and (chosen[i].get_parent() as PenLayer).can_change()):
			left.append(chosen[i])
	if left.size() != chosen.size():
		choose(left)
		return
	if _doing == Doing.FRAMING:
		return
	_frame.visible = not chosen.is_empty() and chosen[0].visible
	if _frame.visible:
		var handles: Array[Vector2] = []
		if only() is BoardArrow:
			handles = [_arrow_end(0), _arrow_end(1)]
		else:
			var middle := _shown_box().get_center()
			handles = [middle + (_shown_box().size * 0.5 + Vector2.ONE * LayerOutline.GAP).rotated(_shown_angle())]
		if _doing != Doing.TURNING:
			_turner = -1.0
			if turner_place().y < top_edge + LayerOutline.HANDLE:
				_turner = 1.0
		_frame.show_boxes(_shown_box(), _shown_angle(), handles, _turner if _can_turn() else 0.0, _boxes,
			_board.get_global_transform_with_canvas() * _change, _tail_places())


## The parts of the chosen bubble's tail, on the screen.
func _tail_places() -> Array[Vector2]:
	var places: Array[Vector2] = []
	var bubble := only() as BoardBubble
	if bubble != null and _doing in [Doing.NOTHING, Doing.TAILING, Doing.MOVING, Doing.RESIZING]:
		var layer := bubble.get_parent() as PenLayer
		for place: Vector2 in bubble.tail_places():
			places.append(layer.get_global_transform_with_canvas() * place)
	return places


## Where the round handle for turning is, on the screen.
func turner_place() -> Vector2:
	return LayerOutline.turner_of(_shown_box(), _shown_angle(), _turner)


## The frame around what is chosen, on the screen: upright, to be turned by `_shown_angle`.
func _shown_box() -> Rect2:
	if only() != null:
		return BoardItem.changed_box(only().get_global_transform_with_canvas(), only().upright_box())
	return BoardItem.changed_box(_board.get_global_transform_with_canvas() * _change, _around)


func _shown_angle() -> float:
	return (only().transform if only() != null else _change).get_rotation()


func use(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var to_screen := _board.get_global_transform_with_canvas()
	var unit := 1.0 / to_screen.get_scale().x
	var here := to_screen.affine_inverse() * mouse.position
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	if _doing != Doing.NOTHING:
		_drag(here, unit, mouse.shift_pressed)
		if is_left and not button.pressed:
			_let_go()
	elif is_left and button.pressed:
		_press(here, unit, mouse.position, mouse.shift_pressed)
	elif button == null:
		var item := _board.item_at(here, REACH * unit)
		_hover.visible = false
		if item != null and item not in chosen:
			_hover.show_item(item, "Moves: " + item.kind())


## Puts what `make` returns for each chosen object in its place, as one Undo step.
func change_chosen(make: Callable) -> void:
	var by: Array[BoardItem] = []
	_board.begin_action()
	for item: BoardItem in chosen:
		by.append(make.call(item))
		by[-1].id = item.id
	_board.swap(chosen, by)
	_board.end_action()
	_board.follow()
	choose(by)


## Adds a connection point where one taps the edge of the chosen shape, or takes an
## added one away. A tap elsewhere ends it: then this is false.
func change_spots(mouse: InputEventMouse, button: InputEventMouseButton) -> bool:
	var shape := only() as BoardShape
	var to_layer := (shape.get_parent() as PenLayer).get_global_transform_with_canvas().affine_inverse()
	var here := to_layer * mouse.position
	var reach := FigureTool.SPOT_REACH * to_layer.get_scale().x
	var spot := shape.spot_at(here, reach)
	var edge := shape.spot_on_edge(here)
	var is_on_edge := shape.spot_place(edge).distance_to(here) < reach
	_marks.show_for(shape, spot)
	if button == null or not button.pressed or button.button_index != MOUSE_BUTTON_LEFT:
		return true
	var added := shape.added.duplicate()
	if spot in added:
		added.erase(spot)
	elif is_on_edge and spot == BoardItem.NOWHERE:
		added.append(edge)
	elif not is_on_edge:
		return false
	change_chosen(func(item: BoardItem) -> BoardItem: return item.with({"added": added}))
	_marks.show_for(only(), BoardItem.NOWHERE)
	return true


func remove_chosen() -> void:
	if not chosen.is_empty() and not is_busy():
		_board.begin_action()
		_board.swap(chosen, [] as Array[BoardItem])
		_board.end_action()
		choose_one(null)


func _press(here: Vector2, unit: float, on_screen: Vector2, adds: bool) -> void:
	_from = here
	_moved = false
	_remember_shape()
	if only() is BoardArrow:
		_ends_before = (only() as BoardArrow).ends.duplicate()
		_held_before = (only() as BoardArrow).held.duplicate()
		_spots_before = (only() as BoardArrow).spots_held.duplicate()
	_pressed = null
	var places := _tail_places()
	for i: int in places.size() if not adds else 0:
		if places[i].distance_to(on_screen) < HANDLE_REACH * (1.0 if i == 0 else 0.7):
			_part = i as BoardBubble.Part
			_doing = Doing.TAILING
			return
	if only() is BoardArrow and not adds:
		for i: int in 2:
			if _arrow_end(i).distance_to(on_screen) < HANDLE_REACH:
				_end = i
				_doing = Doing.BENDING
				return
	elif (not chosen.is_empty() and _can_turn() and turner_place().distance_to(on_screen) < HANDLE_REACH
			and not (adds and _board.item_at(here, REACH * unit) != null)):
		_doing = Doing.TURNING
		_fixed = _to_board(only()) * only().upright_box().get_center() if only() != null else _around.get_center()
		return
	elif not chosen.is_empty() and not adds and _is_on_handle(on_screen):
		_fixed = _to_board(only()) * only().upright_box().position if only() != null else _around.position
		_doing = Doing.RESIZING
		return
	var item := _board.item_at(here, REACH * unit)
	if adds and item != null:
		var others := chosen.duplicate()
		if item in others:
			others.erase(item)
		else:
			others.append(item)
		choose(others)
		return
	var now := Time.get_ticks_msec()
	if (item is BoardText or item is BoardFigure or item is BoardPose or item is BoardShot) and item == _tapped and now - _tapped_ms < DOUBLE_TAP_MS:
		_tapped = null
		choose_one(item)
		edit_wanted.emit(item)
		return
	_tapped = item
	_tapped_ms = now
	_pressed = item
	if not adds and (item in chosen or not chosen.is_empty() and _is_in_frame(here)):
		_doing = Doing.MOVING
	elif item != null:
		choose_one(item)
		_remember_shape()
		_doing = Doing.MOVING
	else:
		if not adds:
			choose_one(null)
		_kept = chosen
		_doing = Doing.FRAMING


## What a press here on the frame of what is chosen would do.
func doing_at(on_screen: Vector2) -> Doing:
	if _can_turn() and turner_place().distance_to(on_screen) < HANDLE_REACH:
		return Doing.TURNING
	return Doing.RESIZING if _is_on_handle(on_screen) else Doing.MOVING


## Begins a drag of what is chosen, for the black arrow.
func start(doing: Doing, from: Vector2) -> void:
	_from = from
	_moved = true
	_remember_shape()
	var middle := doing == Doing.TURNING
	if only() != null:
		var box := only().upright_box()
		_fixed = _to_board(only()) * (box.get_center() if middle else box.position)
	else:
		_fixed = _around.get_center() if middle else _around.position
	_doing = doing


## What the drag has done so far, on the board.
func change() -> Transform2D:
	return _change


func _remember_shape() -> void:
	_shape_before = (only() as BoardShape).drag_values() if only() is BoardShape else {}


## Does the drag change the shape itself, and not only where it is shown?
func _is_forming() -> bool:
	return only() is BoardShape and (_doing in [Doing.RESIZING, Doing.TAILING] or _doing == Doing.MOVING and only() is BoardBubble)


## Only the picture follows the pen; the objects themselves change when they are let go.
func _drag(here: Vector2, unit: float, in_steps: bool) -> void:
	_moved = _moved or here.distance_to(_from) > DRAG_STARTS * unit
	if not _moved:
		return
	if _doing == Doing.FRAMING:
		var frame := Rect2(_from, Vector2.ZERO).expand(here)
		var items := _kept.duplicate()
		for item: BoardItem in _board.items_within(frame):
			if item not in _kept:
				items.append(item)
		choose(items)
		var to_screen := _board.get_global_transform_with_canvas()
		_frame.show_framing(to_screen * frame, _boxes, to_screen)
		return
	if _doing == Doing.BENDING:
		_bend(here, unit)
		return
	if _is_forming():
		var shape := only() as BoardShape
		var on_layer := here - (shape.get_parent() as PenLayer).position
		if _doing == Doing.RESIZING:
			shape.box = shape.box_dragged_to(on_layer)
		elif _doing == Doing.TAILING:
			(shape as BoardBubble).drag_tail(_part, on_layer, DRAG_STARTS * 2.0 * unit)
		else:
			# Only the bubble moves; its tail goes on pointing at who speaks.
			shape.box = Rect2(_shape_before.box.position + here - _from, _shape_before.box.size)
		_board.follow()
		refresh()
		return
	if _doing == Doing.MOVING:
		_change = Transform2D(0.0, here - _from)
	elif _doing == Doing.TURNING:
		var before := only().angle if only() != null else 0.0
		var angle := before + (_from - _fixed).angle_to(here - _fixed)
		var straight := snappedf(angle, PI * 0.5)
		if in_steps:
			angle = snappedf(angle, TURN_STEP)
		elif absf(angle - straight) < TURN_CATCH:
			angle = straight
		_change = BoardItem.turn_around(_fixed, angle - before)
	else:
		var size := maxf((here - _fixed).length() / maxf((_from - _fixed).length(), unit), SMALLEST)
		_change = Transform2D(0.0, Vector2.ONE * size, 0.0, _fixed * (1.0 - size))
	for item: BoardItem in chosen:
		item.preview(_on_layer(item))
	refresh()


func _let_go() -> void:
	var was := _doing
	var has_formed := _is_forming()
	_doing = Doing.NOTHING
	if _moved:
		_tapped = null
	if was == Doing.FRAMING:
		choose(chosen)
	elif _moved and (was == Doing.BENDING or has_formed):
		# The new form is in the object itself. It goes into the new one, and the old one
		# gets its own back for Undo.
		var formed := only().with({})
		_hover.visible = false
		if was == Doing.BENDING:
			(only() as BoardArrow).ends = _ends_before
			(only() as BoardArrow).held = _held_before
			(only() as BoardArrow).spots_held = _spots_before
			_marks.visible = false
		else:
			for property: String in _shape_before:
				only().set(property, _shape_before[property])
		change_chosen(func(_item: BoardItem) -> BoardItem: return formed)
	elif _moved:
		var changes := chosen.map(_on_layer)
		for item: BoardItem in chosen:
			item.preview(Transform2D.IDENTITY)
		_change = Transform2D.IDENTITY
		var next := [0]
		change_chosen(func(item: BoardItem) -> BoardItem:
			next[0] += 1
			return item.copy(changes[next[0] - 1], 1.0))
	elif was == Doing.MOVING:
		# A tap without a drag: only what was tapped stays chosen.
		choose_one(_pressed)


## Drags one end of the chosen arrow; it takes hold of what is under the pen.
func _bend(here: Vector2, unit: float) -> void:
	var arrow := only() as BoardArrow
	var target := _board.attachable_at(here, REACH * unit)
	if target != null and target.id == arrow.held[1 - _end]:
		target = null
	_hover.visible = target != null
	_marks.visible = target != null
	var spot := BoardItem.NOWHERE
	if target != null:
		spot = target.spot_at(here - (target.get_parent() as PenLayer).position, FigureTool.SPOT_REACH * unit)
		_marks.show_for(target, spot)
		_hover.show_item(target, "")
	arrow.held[_end] = target.id if target != null else 0
	arrow.spots_held[_end] = spot
	arrow.ends[_end] = here - (arrow.get_parent() as PenLayer).position
	_board.follow()
	refresh()


func _arrow_end(which: int) -> Vector2:
	var arrow := only() as BoardArrow
	return arrow.get_global_transform_with_canvas() * arrow.shown_end(which)


## The change of the drag as the layer of this object sees it.
func _on_layer(item: BoardItem) -> Transform2D:
	var place := Transform2D(0.0, (item.get_parent() as PenLayer).position)
	return place.affine_inverse() * _change * place


## From an upright item to the board.
func _to_board(item: BoardItem) -> Transform2D:
	return Transform2D(0.0, (item.get_parent() as PenLayer).position) * item.turn()


func _can_turn() -> bool:
	return only() is not BoardArrow and only() is not BoardShot


func _is_in_frame(here: Vector2) -> bool:
	if only() is BoardShot:
		return false # Things in a shot are chosen, not the shot moved.
	if only() != null:
		return only().upright_box().has_point(_to_board(only()).affine_inverse() * here)
	return _around.has_point(here)


func _is_on_handle(on_screen: Vector2) -> bool:
	var box := _shown_box()
	var here := BoardItem.turn_around(box.get_center(), -_shown_angle()) * on_screen
	return box.end.distance_to(here) < (HANDLE_REACH_INSIDE if box.has_point(here) else HANDLE_REACH)
