extends RefCounted
## The shapes on a board as a mind map: an arrow leads from a topic to its subtopic.

const ArrowRoute = preload("arrow_route.gd")
const BoardArrow = preload("board_arrow.gd")
const BoardItem = preload("board_item.gd")
const BoardShape = preload("board_shape.gd")
const BoardText = preload("board_text.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const TopicTree = preload("topic_tree.gd")

## Size of a new subtopic and its distance from the topic and the next one, on the screen.
const BRANCH_SIZE: Vector2 = Vector2(120.0, 50.0)
const BRANCH_GAP: Vector2 = Vector2(80.0, 16.0)

var _things: Dictionary = {}
var _places: Dictionary = {}
## Subtopics of each topic: [id, text of the arrow].
var _kids: Dictionary = {}
var _parents: Dictionary = {}


func _init(board: PenBoard) -> void:
	var arrows: Array[BoardArrow] = []
	for layer: PenLayer in board.get_children():
		if not layer.visible:
			continue
		for item: BoardItem in layer.get_children():
			if item is BoardArrow:
				arrows.append(item)
			elif item is BoardShape or item is BoardText:
				_things[item.id] = item
				_places[item.id] = item.covers().get_center() + layer.position
				_kids[item.id] = []
	for arrow: BoardArrow in arrows:
		if arrow.held[0] in _things and arrow.held[1] in _things and arrow.held[0] != arrow.held[1]:
			_kids[arrow.held[0]].append([arrow.held[1], arrow.text])
			if arrow.held[1] not in _parents:
				_parents[arrow.held[1]] = arrow.held[0]
	for id: int in _things.keys():
		# A text that nothing leads to or from is a note on the board, not a topic.
		if _things[id] is BoardText and _kids[id].is_empty() and id not in _parents:
			_things.erase(id)
	for id: int in _kids:
		_kids[id].sort_custom(func(a: Array, b: Array) -> bool: return _comes_first(a[0], b[0], _places[id].x))


func parent_of(item: BoardItem) -> BoardItem:
	return _things.get(_parents.get(item.id))


func kids_of(item: BoardItem) -> Array[BoardItem]:
	var found: Array[BoardItem] = []
	for kid: Array in _kids.get(item.id, []):
		found.append(_things[kid[0]])
	return found


## A new subtopic with its arrow, on the same layer: beside the topic, away from the topic
## above that, and below everything that is there already.
func add_kid(topic: BoardShape) -> BoardShape:
	var above := parent_of(topic)
	var way := -1.0 if above != null and topic.covers().get_center().x < above.covers().get_center().x else 1.0
	var kid := BoardShape.new()
	kid.form = BoardShape.Form.BOX if above == null else BoardShape.Form.UNDERLINE
	kid.grows = int(way)
	for property: String in ["color", "thickness", "unit", "letters", "look"]:
		kid.set(property, topic.get(property))
	var unit := topic.unit
	var kid_size := BRANCH_SIZE * unit
	var place := Vector2(topic.covers().end.x + BRANCH_GAP.x * unit if way > 0.0
		else topic.covers().position.x - BRANCH_GAP.x * unit - kid_size.x, topic.covers().get_center().y - kid_size.y * 0.5)
	for other: BoardItem in kids_of(topic):
		if (other.covers().get_center().x > topic.covers().get_center().x) == (way > 0.0):
			place.y = maxf(place.y, other.covers().end.y + BRANCH_GAP.y * unit)
	kid.box = Rect2(place, kid_size)
	var layer := topic.get_parent() as PenLayer
	var others := layer.get_children().filter(func(item: BoardItem) -> bool: return item is BoardShape or item is BoardText)
	others.sort_custom(func(a: BoardItem, b: BoardItem) -> bool: return a.covers().position.y < b.covers().position.y)
	for other: BoardItem in others:
		if other.covers().intersects(kid.box):
			kid.box = Rect2(Vector2(place.x, other.covers().end.y + BRANCH_GAP.y * unit), kid_size)
	var arrow := BoardArrow.new()
	arrow.route = ArrowRoute.Kind.CURVE
	arrow.heads = BoardArrow.Heads.NONE
	arrow.held = [topic.id, kid.id]
	for property: String in ["color", "thickness", "unit"]:
		arrow.set(property, topic.get(property))
	layer.add_child(arrow)
	layer.add_child(kid)
	return kid


## One line for each topic, with a tab for each level. From one topic, or from all
## that have none above them.
func outline(from: BoardItem = null) -> String:
	var lines := PackedStringArray()
	var seen: Dictionary = {}
	if from != null:
		_write(from.id, "", 0, lines, seen)
	else:
		var starts := _things.keys().filter(func(id: int) -> bool: return id not in _parents)
		var others := _things.keys().filter(func(id: int) -> bool: return id in _parents)
		for ids: Array in [starts, others]:
			ids.sort_custom(func(a: int, b: int) -> bool: return _comes_first(a, b, -INF))
			for id: int in ids:
				# The others are only left when topics lead round in a circle.
				if id not in seen:
					_write(id, "", 0, lines, seen)
	return "\n".join(lines)


func _write(id: int, label: String, level: int, lines: PackedStringArray, seen: Dictionary) -> void:
	var words: String = " ".join(str(_things[id].get("text")).split("\n", false)).strip_edges()
	if words == "" and _kids[id].is_empty() and level == 0:
		return
	if words == "":
		words = "(no text)"
	if label != "":
		words = "%s: %s" % [" ".join(label.split("\n", false)), words]
	if id in seen:
		lines.append("\t".repeat(level) + words + " (see above)")
		return
	seen[id] = true
	lines.append("\t".repeat(level) + words)
	for kid: Array in _kids[id]:
		_write(kid[0], kid[1], level + 1, lines, seen)


## Right of the parent goes before left of it, then from top to bottom.
func _comes_first(a: int, b: int, parent_x: float) -> bool:
	var left_a: bool = _places[a].x < parent_x
	var left_b: bool = _places[b].x < parent_x
	if left_a != left_b:
		return left_b
	return _places[a].y < _places[b].y or _places[a].y == _places[b].y and _places[a].x < _places[b].x
