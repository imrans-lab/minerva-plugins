extends MenuButton
## Moves what is chosen, or what the dashes are around, to a new layer above all others or
## to one of the layers there are. It stays where it is seen.

const AreaMover = preload("area_mover.gd")
const BoardItem = preload("board_item.gd")
const ObjectTool = preload("object_tool.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")

signal moved(items: Array[BoardItem], title: String)

const NEW: int = 0

var _board: PenBoard = null
var _objects: ObjectTool = null
var _mover: AreaMover = null
var _is_idle: Callable = Callable()
## The layers in the list; the first entry of the list is not one of them.
var _layers: Array[PenLayer] = []


func use(board: PenBoard, objects: ObjectTool, mover: AreaMover, is_idle: Callable) -> void:
	_board = board
	_objects = objects
	_mover = mover
	_is_idle = is_idle
	about_to_popup.connect(_fill)
	get_popup().id_pressed.connect(func(id: int) -> void: move(null if id == NEW else _layers[id - 1]))


## The front layer comes first, as in the list of layers.
func _fill() -> void:
	var list := get_popup()
	list.clear()
	list.add_item("New layer on top", NEW)
	list.add_separator("Move to")
	_layers.assign(_board.get_children())
	_layers.reverse()
	for i: int in _layers.size():
		var layer := _layers[i]
		list.add_item(layer.title + ("" if layer.can_change() else " (locked)" if layer.locked else " (hidden)"), i + 1)
		var holds_all := not _objects.chosen.is_empty() and _objects.chosen.all(func(item: BoardItem) -> bool: return item.get_parent() == layer)
		list.set_item_disabled(-1, not layer.can_change() or holds_all)


## Without a layer, to a new one above all others.
func move(to: PenLayer = null) -> void:
	if not _is_idle.call() or to != null and not is_instance_valid(to):
		return
	var steps := _board.steps()
	var items := _objects.chosen
	if items.is_empty():
		items = await _mover.cut_pieces()
	if items.is_empty():
		_mover.missed.emit()
		return
	var was_cut := _board.steps() > steps
	var there := _board.move_to(items, to)
	if was_cut:
		_board.join_steps() # Cutting out and moving are one step for Undo.
	moved.emit(there, _board.active.title)
