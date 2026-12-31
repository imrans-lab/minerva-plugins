extends Node2D
## The black arrow: moves, resizes and turns what the chosen area is around, as in Adobe's
## programs. The area is cut out of its layer when a drag really begins, and from then on
## the pieces are ordinary objects, which ObjectTool drags. The area goes with them.

const AreaTool = preload("area_tool.gd")
const BoardArea = preload("board_area.gd")
const BoardArrow = preload("board_arrow.gd")
const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardShape = preload("board_shape.gd")
const LayerOutline = preload("layer_outline.gd")
const ObjectCopies = preload("object_copies.gd")
const ObjectTool = preload("object_tool.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")

## Nothing to move is in the area.
signal missed
signal working_changed

var is_in_use: bool = false

var _board: PenBoard = null
var _camera: BoardCamera = null
var _tool: AreaTool = null
var _objects: ObjectTool = null
var _frame: LayerOutline = LayerOutline.new()
## The area's box on the board, and the side of its handle for turning.
var _box: Rect2 = Rect2()
var _turner: float = -1.0
## The pieces while the area is around just them.
var _held: Array = []
var _is_pressed: bool = false
## With Alt held, a copy is dragged and the picture stays whole.
var _copies: bool = false
var _is_working: bool = false:
	set(value):
		_is_working = value
		working_changed.emit()
var _from: Vector2 = Vector2.ZERO
var _doing: ObjectTool.Doing = ObjectTool.Doing.MOVING
## What the mouse did while the pieces were being cut out.
var _waiting: Array[InputEventMouse] = []
## This drag's `before`, `after`, `area_before`, `area_after`; `is_first` when it cut.
var _move: Dictionary = {}


func use_board(board: PenBoard, camera: BoardCamera, tool: AreaTool, objects: ObjectTool) -> void:
	_board = board
	_camera = camera
	_tool = tool
	_objects = objects
	add_child(_frame)
	_tool.area_changed.connect(func() -> void:
		_box = _tool.area.bounds() if _tool.area != null else Rect2())


func is_busy() -> bool:
	return _is_pressed or _is_working or not _move.is_empty()


## Is it cutting out, for which the board must stay as it is? A drag may go on.
func is_working() -> bool:
	return _is_working


## Are the pieces cut out already, and still chosen?
func holds_pieces() -> bool:
	return not _held.is_empty() and _are_here(_held) and _held[0] in _objects.chosen


func _process(_delta: float) -> void:
	if not _move.is_empty() and _objects.is_busy():
		_tool.moved = _objects.change()
	_frame.visible = is_in_use and _tool.area != null and not holds_pieces() and _move.is_empty()
	if _frame.visible:
		var box := _shown_box()
		_turner = -1.0
		if LayerOutline.turner_of(box, 0.0, _turner).y < _objects.top_edge + LayerOutline.HANDLE:
			_turner = 1.0
		_frame.show_boxes(box, 0.0, [box.end + Vector2.ONE * LayerOutline.GAP] as Array[Vector2], _turner,
			[] as Array[PackedVector2Array], Transform2D.IDENTITY)


func _shown_box() -> Rect2:
	return _board.get_global_transform_with_canvas() * _box


func use(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	if _is_working:
		_waiting.append(mouse)
	elif not _move.is_empty():
		_objects.use(mouse, button)
		if not _objects.is_busy():
			_finish()
	elif is_left and button.pressed and _tool.area != null:
		_is_pressed = true
		_from = mouse.position
		_copies = mouse.alt_pressed
		_doing = _objects.doing_at(_from) if holds_pieces() else _doing_at(_from)
	elif is_left:
		_is_pressed = false
	elif _is_pressed and mouse.position.distance_to(_from) > ObjectTool.DRAG_STARTS:
		_is_pressed = false
		_waiting = [mouse]
		_start()


func _doing_at(on_screen: Vector2) -> ObjectTool.Doing:
	var box := _shown_box()
	if LayerOutline.turner_of(box, 0.0, _turner).distance_to(on_screen) < ObjectTool.HANDLE_REACH:
		return ObjectTool.Doing.TURNING
	var reach := ObjectTool.HANDLE_REACH_INSIDE if box.has_point(on_screen) else ObjectTool.HANDLE_REACH
	return ObjectTool.Doing.RESIZING if box.end.distance_to(on_screen) < reach else ObjectTool.Doing.MOVING


func _start() -> void:
	_is_working = true
	var from := _board.get_global_transform_with_canvas().affine_inverse() * _from
	_move = {"before": _held, "area_before": _tool.area, "is_first": _copies or not holds_pieces()}
	if _move.is_first:
		var pieces := (await _put_copies() if _copies else await _cut())
		if pieces.is_empty():
			_move = {}
			_is_working = false
			missed.emit()
			return
		_objects.choose(pieces)
	_objects.start(_doing, from)
	_is_working = false
	for mouse: InputEventMouse in _waiting.duplicate():
		use(mouse, mouse as InputEventMouseButton)


func _put_copies() -> Array[BoardItem]:
	var copies := ObjectCopies.new()
	await take_copies(copies)
	_move.before = []
	if not _board.active.can_change() and not _objects.chosen.is_empty():
		_board.use_layer(_objects.chosen[0].get_parent())
	var pieces := copies.put_on(_board, 0.0)
	if not pieces.is_empty():
		_board.join_next()
	return pieces


## Copies what is chosen, or what is in the area when nothing is. The board stays as it is.
func take_copies(into: ObjectCopies) -> void:
	if _tool.area == null or not _objects.chosen.is_empty():
		into.take(_objects.chosen)
		return
	var was_working := _is_working
	_is_working = true
	into.take(await _separate(true), _board.active)
	_is_working = was_working


## Cuts out what is in the area, for something else to be done with it.
func cut_pieces() -> Array[BoardItem]:
	if _tool.area == null:
		return []
	_is_working = true
	var pieces := await _separate(false)
	_move = {}
	_is_working = false
	return pieces


func _cut() -> Array[BoardItem]:
	return await _separate(false)


## From the layer in use or, when nothing of it is in the area, from the front one that has something.
func _separate(only_copies: bool) -> Array[BoardItem]:
	var first := _board.active
	var layers := _board.get_children()
	layers.reverse()
	layers.erase(first)
	layers.push_front(first)
	for layer: PenLayer in layers:
		if not layer.can_change():
			continue
		_board.use_layer(layer)
		var items := layer.get_children()
		var pieces := await _tool.separate(true, _tool.area, only_copies)
		if not pieces.is_empty() and only_copies:
			return pieces
		if not pieces.is_empty():
			_move.before = items.filter(func(item: BoardItem) -> bool: return not item.is_inside_tree() or item in pieces)
			if items.any(func(item: BoardItem) -> bool: return not item.is_inside_tree()):
				_board.join_next() # Cutting out and moving are one step for Undo.
			return pieces
	_board.use_layer(first)
	return []


func _finish() -> void:
	_is_working = true
	_waiting.clear()
	_board.join_done()
	_held = _objects.chosen.duplicate()
	_move.after = _held
	# The tail of a bubble and an arrow that holds something stay behind, so their form changes.
	if (_doing == ObjectTool.Doing.MOVING and not _move.is_first and _objects.only() is not BoardShape
			and not _objects.chosen.any(func(item: BoardItem) -> bool: return item is BoardArrow)):
		_move.area_after = _tool.area.moved_by(_held[0].covers().position - _move.before[0].covers().position)
	else:
		_move.area_after = await _area_around(_objects.chosen)
	_tool.moved = Transform2D.IDENTITY
	_tool.set_area(_move.area_after)
	_board.mark_step(_move)
	_move = {}
	_is_working = false


## The area that is just as these objects of one layer are.
func _area_around(items: Array[BoardItem]) -> BoardArea:
	if items.is_empty():
		return null
	var part := items[0].covers()
	for item: BoardItem in items:
		part = part.merge(item.covers())
	var place := (items[0].get_parent() as PenLayer).position
	var around := BoardArea.new(Rect2(part.position + place, part.size), _tool.area.unit())
	var size := around.image.get_size()
	var white := BoardArea.empty(size)
	white.fill(Color.WHITE)
	var picture := await _camera.shoot(items, Rect2(part.position, around.box.size), size)
	around.image.blit_rect_mask(white, picture, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	return around


## Undo or Redo: the area goes back with what it was around.
func follow(step: Callable) -> bool:
	if not step.call():
		return false
	var move := _board.touched
	if not move.is_empty():
		_held = move.after if _board.was_redone else [] if move.is_first else move.before
		_tool.set_area(move.area_after if _board.was_redone else move.area_before)
		if is_in_use:
			var pieces: Array[BoardItem] = []
			pieces.assign(_held)
			_objects.choose(pieces)
	return true


func _are_here(items: Array) -> bool:
	return items.all(func(item: Variant) -> bool: return is_instance_valid(item) and item.is_inside_tree())
