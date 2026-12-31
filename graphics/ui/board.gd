extends Node2D
## The layers on the board, what can be done with them, and Undo.
## The first child is the layer at the back.
##
## Erasing cuts the strokes themselves; nothing is painted over them. So what is
## left can still be moved and stays sharp at every zoom.

const BoardArea = preload("board_area.gd")
const BoardArrow = preload("board_arrow.gd")
const BoardBubble = preload("board_bubble.gd")
const BoardFile = preload("board_file.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardPose = preload("board_pose.gd")
const BoardShot = preload("board_shot.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PenSample = preload("pen_sample.gd")
const PenStroke = preload("stroke.gd")

## Layers were added, removed, reordered, renamed or chosen.
signal layers_changed
## Something was done, undone or redone.
signal changed

## While erasing, long strokes are kept in parts of this size, so that each
## movement redraws only the part under the eraser.
const PART_SAMPLES: int = 48
## Undo keeps what was erased or replaced, so without an end it would fill the memory.
const UNDO_STEPS: int = 100
## Pictures are large, so they can end it sooner.
const UNDO_PICTURE_BYTES: int = 256 * 1024 * 1024

## The layer that is drawn on.
var active: PenLayer = null
## The file this board belongs to. Undo of opening another board brings it back too.
var file: BoardFile = BoardFile.new()

## The board as it was before each action, oldest first (see `_snapshot`).
var _history: Array[Dictionary] = []
## What was undone, newest last.
var _undone: Array[Dictionary] = []
var _layers_made: int = 0
## The layers that flattening has hidden, in that order, so that Undo shows them again.
var _flattened: Array[int] = []
var _split_any: bool = false
var _erased_any: bool = false
var _joins_next: bool = false
## The board between two actions that are one step for Undo.
var _between: Dictionary = {}
## What `mark_step` said about the step that Undo or Redo came to last.
var touched: Dictionary = {}
var was_redone: bool = false


func _ready() -> void:
	active = _new_layer()
	add_child(active)


func begin_action() -> void:
	_erased_any = false
	if _joins_next:
		_joins_next = false
		_between = _snapshot()
		return
	_history.append(_snapshot())
	while _history.size() > UNDO_STEPS or _history.size() > 1 and _picture_bytes() > UNDO_PICTURE_BYTES:
		var oldest: Dictionary = _history.pop_front()
		_free_gone([oldest], _history[0])


## Of this board alone, else the pictures of another tab would end the Undo here.
func _picture_bytes() -> int:
	var images: Dictionary = {}
	for picture: BoardPicture in BoardPicture.all:
		if picture.board_id != get_instance_id():
			continue
		images[picture.image] = picture.image.get_width() * picture.image.get_height() * 4
		for mask: Image in [picture.mask, picture.made_with]:
			if mask != null:
				images[mask] = mask.get_width() * mask.get_height() * 4
	for step: Dictionary in _history + _undone:
		for area: Variant in step.get("done", {}).values():
			if area is BoardArea:
				images[area.image] = area.image.get_width() * area.image.get_height() * 4
	return images.values().reduce(func(sum: int, bytes: int) -> int: return sum + bytes, 0)


## Drops the action if it changed nothing, so Undo never seems to do nothing.
func end_action() -> void:
	if _history.is_empty():
		return
	if _split_any and not _erased_any:
		var split := _snapshot()
		_restore(_history[-1])
		_free_gone([split], _history.pop_back())
	elif _history[-1] == _snapshot():
		_history.pop_back()
	else:
		if _split_any:
			_join_parts()
		# The board as it was before this action: Undo still needs all of that.
		_free_gone(_undone, _history[-1])
		_undone.clear()
		changed.emit()
	_split_any = false


## Moves objects to this layer, or to a new one in front of all, without moving them on
## the screen. They keep their order, and what holds on to them goes on doing so.
func move_to(items: Array[BoardItem], layer: PenLayer) -> Array[BoardItem]:
	var in_order := items.duplicate()
	in_order.sort_custom(func(a: BoardItem, b: BoardItem) -> bool: return b.is_greater_than(a))
	begin_action()
	if layer == null:
		layer = _new_layer()
		add_child(layer)
	var there: Array[BoardItem] = []
	for item: BoardItem in in_order:
		var away := (item.get_parent() as PenLayer).position - layer.position
		there.append(item.copy(Transform2D(0.0, away), 1.0))
		there[-1].id = item.id
	swap(in_order, [] as Array[BoardItem])
	for item: BoardItem in there:
		layer.add_child(item)
	active = layer
	end_action()
	follow()
	layers_changed.emit()
	return there


## The next action will be one step for Undo with the last one. `join_done` comes after it.
func join_next() -> void:
	_joins_next = true


## Only now nothing else holds on to what was there between the two.
func join_done() -> void:
	_joins_next = false
	if not _between.is_empty():
		_free_gone([_between], {"layers": _history[-1].layers + _snapshot().layers})
		_between = {}


## Keeps this with the last step, for `touched`.
func mark_step(done: Dictionary) -> void:
	_history[-1]["done"] = done


## False when there is nothing to undo, as Minerva's panels answer it.
func undo() -> bool:
	if _history.is_empty():
		return false
	_go_to(_history, _undone)
	was_redone = false
	changed.emit()
	return true


func redo() -> bool:
	if _undone.is_empty():
		return false
	_go_to(_undone, _history)
	was_redone = true
	changed.emit()
	return true


func _go_to(from: Array[Dictionary], back: Array[Dictionary]) -> void:
	var step: Dictionary = from.pop_back()
	touched = step.get("done", {})
	back.append(_snapshot())
	back[-1]["done"] = touched
	_restore(step)


## What was done before can no longer be undone.
func forget_history() -> void:
	_free_gone(_history + _undone, _snapshot())
	_history.clear()
	_undone.clear()


func _restore(state_of_board: Dictionary) -> void:
	# One of the two lists is the other one with more at its end.
	for id: int in _flattened.slice(state_of_board.flattened.size()):
		(instance_from_id(id) as PenLayer).visible = true
	for id: int in state_of_board.flattened.slice(_flattened.size()):
		(instance_from_id(id) as PenLayer).visible = false
	_flattened = state_of_board.flattened.duplicate()
	for layer: PenLayer in get_children():
		remove_child(layer)
	for state: Dictionary in state_of_board.layers:
		var layer: PenLayer = state.layer
		layer.title = state.title
		layer.opacity = state.opacity
		layer.position = state.position
		if layer.get_children() != state.strokes:
			for item: Node in layer.get_children():
				layer.remove_child(item)
			for item: Node in state.strokes:
				layer.add_child(item)
		add_child(layer)
	active = state_of_board.active
	file = state_of_board.file
	layers_changed.emit()


func stroke_count() -> int:
	return active.get_child_count()


## All one sees up to the last of these items, but no people and no speech bubbles.
func shown_up_to(items: Array[BoardItem]) -> Array[BoardItem]:
	var shown: Array[BoardItem] = []
	var here: Array[BoardItem] = []
	for layer: PenLayer in get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			if item.is_ink() and item is not BoardPose and item is not BoardBubble:
				here.append(item)
			if item in items:
				shown.append_array(here)
				here.clear()
	return shown


## The visible layers' strokes, on the board.
func area() -> Rect2:
	var all := Rect2()
	for layer: PenLayer in get_children():
		var part := layer.area()
		if layer.visible and part.has_area():
			all = all.merge(part) if all.has_area() else part
	return all


## The front layer with ink at this place that may be changed, or null.
func layer_at(on_board: Vector2, reach: float) -> PenLayer:
	var item := item_at(on_board, reach)
	return item.get_parent() if item != null else null


## The front item at this place that may be changed, or null. What is drawn there
## goes before a shape that only surrounds the place.
func item_at(on_board: Vector2, reach: float) -> BoardItem:
	for shot: BoardShot in shots():
		var its_layer := shot.get_parent() as PenLayer
		if its_layer.can_change() and shot.is_at(on_board - its_layer.position, reach):
			return shot
	for inside: bool in [false, true]:
		for i: int in range(get_child_count() - 1, -1, -1):
			var layer := get_child(i) as PenLayer
			var item := layer.item_at(on_board, reach, inside) if layer.can_change() else null
			if item != null:
				return item
	return null


## The items of this group on this board; another tab may have a board too.
func _mine(group: String) -> Array[Node]:
	return get_tree().get_nodes_in_group(group).filter(is_ancestor_of)


func shots() -> Array[BoardShot]:
	var found: Array[BoardShot] = []
	found.assign(_mine("shots"))
	return found


func find(id: int) -> BoardItem:
	for layer: PenLayer in get_children():
		for item: BoardItem in layer.get_children():
			if item.id == id:
				return item
	return null


## The smallest shape or text at this place that an arrow can hold, or null.
func attachable_at(on_board: Vector2, reach: float) -> BoardItem:
	var found: BoardItem = null
	for item: BoardItem in _mine("attachable"):
		var on_layer := on_board - (item.get_parent() as PenLayer).position
		if (item.is_visible_in_tree() and (item.is_at(on_layer, reach) or item.surrounds(on_layer))
				and (found == null or item.covers().get_area() < found.covers().get_area())):
			found = item
	return found


func _process(_delta: float) -> void:
	follow()


## Lets the arrows find what they hold.
func follow() -> void:
	var arrows: Array[BoardArrow] = []
	for layer: PenLayer in get_children():
		for arrow: BoardArrow in layer.arrows:
			arrows.append(arrow)
	if arrows.is_empty():
		return
	var things: Dictionary = {}
	for item: BoardItem in _mine("attachable"):
		things[item.id] = item
	for arrow: BoardArrow in arrows:
		arrow.follow(things)


## The items that lie wholly in this part of the board and may be changed.
func items_within(on_board: Rect2) -> Array[BoardItem]:
	var found: Array[BoardItem] = []
	for layer: PenLayer in get_children():
		if layer.can_change():
			var on_layer := Rect2(on_board.position - layer.position, on_board.size)
			for item: BoardItem in layer.get_children():
				if on_layer.encloses(item.covers()):
					found.append(item)
	return found


## Puts items in the place of others; without `by`, or for a null in it, the old one is only
## taken away.
## Call between `begin_action` and `end_action`, which keeps the old ones for Undo.
func swap(old: Array[BoardItem], by: Array[BoardItem]) -> void:
	for i: int in old.size():
		var layer := old[i].get_parent()
		var place := old[i].get_index()
		layer.remove_child(old[i])
		if not by.is_empty() and by[i] != null:
			layer.add_child(by[i])
			layer.move_child(by[i], place)


func choose(layer: PenLayer) -> void:
	active = layer
	layers_changed.emit()


func rename(layer: PenLayer, title: String) -> void:
	begin_action()
	layer.title = title
	end_action()
	layers_changed.emit()


## A new empty layer just in front of the one in use.
func add_layer() -> void:
	begin_action()
	_put_in_front_of_active(_new_layer())
	end_action()


## Something that came from elsewhere gets a layer of its own in front. The layer in use
## stays in use.
## In front of everything, or just above the layer `above`.
## With `old`, one thing on the board also becomes `by`, as part of the same action.
func add_on_new_layer(item: BoardItem, title: String, above: PenLayer = null, old: BoardItem = null, by: BoardItem = null) -> void:
	begin_action()
	if old != null:
		swap([old] as Array[BoardItem], [by] as Array[BoardItem])
	var layer := _new_layer()
	layer.title = title
	layer.add_child(item)
	add_child(layer)
	if above != null:
		move_child(layer, above.get_index() + 1)
	active = layer # Else the bin for layers would take an older one.
	end_action()
	layers_changed.emit()


## Another board in the place of this one, as one action, so that Undo brings it back.
func replace_all(layers: Array[PenLayer], in_use: int, of_file: BoardFile) -> void:
	begin_action()
	for layer: PenLayer in get_children():
		remove_child(layer)
	if layers.is_empty():
		_layers_made = 0
		layers = [_new_layer()]
	for layer: PenLayer in layers:
		add_child(layer)
	_layers_made = layers.size()
	active = layers[in_use]
	file = of_file
	end_action()
	layers_changed.emit()


func duplicate_layer() -> void:
	begin_action()
	var copy := _new_layer()
	copy.title = active.title + " copy"
	copy.opacity = active.opacity
	copy.position = active.position
	# The arrows of the copy hold the copied shapes.
	var ids: Dictionary = {}
	for item: BoardItem in active.get_children():
		var twin := item.copy(Transform2D.IDENTITY, 1.0)
		ids[item.id] = twin.id
		copy.add_child(twin)
	for item: BoardItem in copy.get_children():
		if item is BoardArrow:
			var arrow := item as BoardArrow
			for i: int in 2:
				arrow.held[i] = ids.get(arrow.held[i], arrow.held[i])
	_put_in_front_of_active(copy)
	end_action()


## The last layer stays: there is always one to draw on.
func remove_layer() -> void:
	if get_child_count() < 2:
		return
	begin_action()
	var place := active.get_index()
	remove_child(active)
	active = get_child(maxi(place - 1, 0))
	end_action()
	layers_changed.emit()


func reorder(layer: PenLayer, place: int) -> void:
	begin_action()
	move_child(layer, clampi(place, 0, get_child_count() - 1))
	end_action()
	layers_changed.emit()


## The hidden layers with a picture in this part of the board.
func hidden_pictures(part: Rect2) -> Array[PenLayer]:
	var hidden: Array[PenLayer] = []
	hidden.assign(get_children().filter(func(layer: PenLayer) -> bool:
		return not layer.visible and layer.get_children().any(func(item: BoardItem) -> bool:
			return item is BoardPicture and Rect2(item.covers().position + layer.position, item.covers().size).intersects(part))))
	return hidden


## Joins the layer in use with the one behind it. False when that is not possible.
func merge_down() -> bool:
	var place := active.get_index()
	if place == 0 or not active.can_change() or not (get_child(place - 1) as PenLayer).can_change():
		return false
	begin_action()
	var below := get_child(place - 1) as PenLayer
	var merged := _new_layer()
	merged.title = below.title
	_copy_ink(below, merged)
	_copy_ink(active, merged)
	remove_child(below)
	remove_child(active)
	add_child(merged)
	move_child(merged, place - 1)
	active = merged
	end_action()
	layers_changed.emit()
	return true


## This picture of all that can be seen takes its place. What it shows is only hidden,
## so one can still change it and flatten again.
func put_flattened(picture: BoardPicture) -> void:
	begin_action()
	for layer: PenLayer in get_children():
		if layer.visible and layer.get_children().any(func(item: BoardItem) -> bool: return item.is_ink()):
			layer.visible = false
			_flattened.append(layer.get_instance_id())
	var flat := _new_layer()
	flat.title = "Flattened"
	flat.add_child(picture)
	add_child(flat)
	active = flat
	end_action()
	layers_changed.emit()


## Fills a wide area with scribbles, to feel how a full board behaves.
func add_crowd(count: int, color: Color) -> void:
	begin_action()
	for _i: int in count:
		var samples: Array[PenSample] = []
		var start := Vector2(randf_range(-12000.0, 12000.0), randf_range(-7000.0, 7000.0))
		var size := randf_range(30.0, 160.0)
		var speed := randf_range(0.06, 0.12)
		for i: int in randi_range(60, 240):
			var at := start + Vector2(i * size * 0.02, 0.0) + Vector2.from_angle(i * speed) * size
			samples.append(PenSample.new(at, 0.3 + 0.25 * sin(i * 0.07), Vector2.ZERO, false, 0))
		active.add_child(PenStroke.from_samples(samples, color, PenStroke.USUAL_THICKNESS))
	end_action()


## Empties the layer in use.
func clear() -> void:
	begin_action()
	for stroke: Node in active.get_children():
		active.remove_child(stroke)
	end_action()


## Rubs out everything on the layer in use that a round eraser touches on its way
## between two points of that layer. Texts, shapes and arrows go as a whole.
func erase(from: Vector2, to: Vector2, radius: float) -> void:
	for item: BoardItem in active.get_children():
		if not item.is_near(from, to, radius):
			continue
		if item is BoardPicture:
			var picture := item as BoardPicture
			if _is_in_last_snapshot(picture):
				picture = picture.own_copy()
				swap([item] as Array[BoardItem], [picture] as Array[BoardItem])
			picture.rub_out(from, to, radius)
			_erased_any = true
			if picture.image.is_invisible():
				active.remove_child(picture)
				picture.free()
			continue
		if item is not PenStroke:
			if not item.is_touched_by(from, to, radius):
				continue
			swap([item] as Array[BoardItem], [] as Array[BoardItem])
			_erased_any = true
			continue
		var stroke := item as PenStroke
		var parts: Array[PenStroke] = [stroke]
		if stroke.samples.size() > PART_SAMPLES + 1:
			parts = _replace(stroke, stroke.in_parts(PART_SAMPLES))
			_split_any = true
		for part: PenStroke in parts:
			var rest: Variant = part.cut(from, to, radius)
			if rest != null:
				_replace(part, rest)
				_erased_any = true


func _new_layer() -> PenLayer:
	var layer := PenLayer.new()
	layer.tint = PenLayer.TINTS[_layers_made % PenLayer.TINTS.size()]
	_layers_made += 1
	layer.title = "Layer %d" % _layers_made
	return layer


## The layer that is drawn on from now on.
func use_layer(layer: PenLayer) -> void:
	active = layer
	layers_changed.emit()


func _put_in_front_of_active(layer: PenLayer) -> void:
	var place := active.get_index() + 1
	add_child(layer)
	move_child(layer, place)
	active = layer
	layers_changed.emit()


func _copy_ink(from: PenLayer, to: PenLayer) -> void:
	for stroke: BoardItem in from.get_children():
		var copy := stroke.copy(Transform2D(0.0, from.position - to.position), from.opacity)
		copy.id = stroke.id
		if copy is BoardPicture:
			(copy as BoardPicture).mask = null # A mask is a tool, not part of the picture.
		to.add_child(copy)


## Whether a layer is shown or locked is not part of an action, as in Photoshop. Only
## what flattening hides is.
func _snapshot() -> Dictionary:
	return {"active": active, "file": file, "flattened": _flattened.duplicate(), "layers": _snapshot_of(get_children())}


func _snapshot_of(layers: Array) -> Array:
	return layers.map(func(layer: PenLayer) -> Dictionary: return {
		"layer": layer, "title": layer.title, "opacity": layer.opacity,
		"position": layer.position, "strokes": layer.get_children()})


func _replace(stroke: PenStroke, by: Array[Array]) -> Array[PenStroke]:
	var pieces: Array[PenStroke] = []
	var layer := stroke.get_parent()
	var place := stroke.get_index()
	var color := stroke.color
	var thickness := stroke.thickness
	layer.remove_child(stroke)
	if not _is_in_last_snapshot(stroke):
		stroke.free()
	for samples: Array[PenSample] in by:
		var piece := PenStroke.from_samples(samples, color, thickness)
		layer.add_child(piece)
		layer.move_child(piece, place + pieces.size())
		pieces.append(piece)
	return pieces


func _is_in_last_snapshot(stroke: BoardItem) -> bool:
	return _history[-1].layers.any(func(state: Dictionary) -> bool: return stroke in state.strokes)


## Parts that still share their end sample were one stroke before the erasing.
func _join_parts() -> void:
	var strokes := active.get_children()
	var i := 0
	while i < strokes.size():
		if strokes[i] is not PenStroke:
			i += 1
			continue
		var joined: Array[PenSample] = (strokes[i] as PenStroke).samples.duplicate()
		var next := i + 1
		while next < strokes.size() and strokes[next] is PenStroke and joined[-1] == (strokes[next] as PenStroke).samples[0]:
			joined.append_array((strokes[next] as PenStroke).samples.slice(1))
			next += 1
		if next > i + 1:
			for k: int in range(i + 1, next):
				_replace(strokes[k], [])
			_replace(strokes[i], [joined])
		i = next


## Frees what is in these states of the board and not in the one that stays. It must
## be sure that no other state still has it: the oldest one's things cannot come back
## later, and what only undone actions made was never on the board before them.
func _free_gone(states: Array[Dictionary], stays: Dictionary) -> void:
	var kept: Dictionary = {}
	for state: Dictionary in stays.layers:
		kept[state.layer] = true
		for item: Node in state.strokes:
			kept[item] = true
	var gone_items: Dictionary = {}
	var gone_layers: Dictionary = {}
	for before: Dictionary in states:
		for state: Dictionary in before.layers:
			for item: Node in state.strokes:
				if item not in kept:
					gone_items[item] = true
			if state.layer not in kept:
				gone_layers[state.layer] = true
	for item: Node in gone_items:
		item.free()
	for layer: Node in gone_layers:
		layer.free()


## Frees what only the history still holds.
func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE:
		return
	var loose: Dictionary = {}
	for before: Dictionary in _history + _undone:
		for state: Dictionary in before.layers:
			for node: Node in [state.layer] + state.strokes:
				if node.get_parent() == null:
					loose[node] = true
	for node: Node in loose:
		node.free()
