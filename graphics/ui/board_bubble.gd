extends "board_shape.gd"
## A speech bubble: a shape with words that make it as large as they need, and a tail one
## can drag. The tail is no thing of its own; its outline is worked out from where it
## points, so it never comes loose from the bubble.

const BoardBubble = preload("board_bubble.gd")

const BUBBLE_NAMES: Dictionary[Form, String] = {Form.ELLIPSE: "speech bubble", Form.CLOUD: "thought bubble",
	Form.BURST: "shout", Form.BOX: "caption"}
## Without words, in screen pixels at the zoom where it was drawn.
const EMPTY: Vector2 = Vector2(120.0, 64.0)
const ROOM_AROUND: float = 10.0
## Words are put on lines so that they are about this much wider than high.
const WIDER: float = 2.2
## A line may always get this long, in heights of a letter.
const SHORT_LINE: float = 6.5
const SHORTEST_TAIL: float = 45.0
const BALANCE_STEPS: int = 8
const TAIL_STEPS: int = 14
## The tail begins this far out, inside of the edge of each form.
const ROOTS: Dictionary[Form, float] = {Form.ELLIPSE: 0.97, Form.CLOUD: 0.84, Form.BURST: 0.72, Form.BOX: 0.95}
## The parts of the tail one can drag; ROOT_A and ROOT_B are the two corners at the bubble.
enum Part { TIP, BEND, ROOT_A, ROOT_B }

var has_tail: bool = true:
	set(value):
		has_tail = value
		queue_redraw()
## Where the tail points, on the layer. It stays there when only the bubble moves.
var tip: Vector2 = Vector2.ZERO:
	set(value):
		tip = value
		queue_redraw()
## How far the middle of the tail is from a straight line, along and beside it, as shares
## of the length.
var bend: Vector2 = Vector2.ZERO:
	set(value):
		bend = value
		queue_redraw()
## How far along the edge the tail begins from the nearest place, as an angle.
var lean: float = 0.0:
	set(value):
		lean = value
		queue_redraw()
## Of the tail where it begins, as a share of the smaller side of the bubble.
var width: float = 0.3:
	set(value):
		width = value
		queue_redraw()
## Someone gave it a size, and the words are put on lines to fit that.
var sized: bool = false


func _init() -> void:
	super()
	filled = true


func kind() -> String:
	return BUBBLE_NAMES[form]


func _blank() -> BoardShape:
	return BoardBubble.new()


func copy(change: Transform2D, alpha: float) -> BoardItem:
	var other := super(change, alpha) as BoardBubble
	other.has_tail = has_tail
	other.tip = change * tip
	other.bend = bend
	other.lean = lean
	other.width = width
	other.sized = sized
	return other


func drag_values() -> Dictionary:
	return {"box": box, "sized": sized, "has_tail": has_tail, "tip": tip, "bend": bend, "lean": lean, "width": width}


func covers() -> Rect2:
	return turn() * _whole_box()


func _whole_box() -> Rect2:
	var all := upright_box()
	if _shows_tail():
		for place: Vector2 in _tail():
			all = all.expand(place)
		all = all.merge(Rect2(when_upright(tip), Vector2.ZERO).grow(line_width() + _puff_size(1.0)))
	return all


# Words

func laid(a_text: String, a_letters: float, a_look: TextLook) -> String:
	var longest := box.size.x / ROOM[form] - ROOM_AROUND * 2.0 * unit if sized else _best_width(a_text, a_letters, a_look)
	longest /= a_letters
	var best := a_look.wrapped(a_text, longest)
	# As narrow as goes with this many lines, so that no word is left alone on the last.
	for i: int in BALANCE_STEPS:
		longest *= 0.93
		var narrower := a_look.wrapped(a_text, longest)
		if narrower.count("\n") > best.count("\n") or a_look.size_of(narrower).x > longest:
			break
		best = narrower
	return best


func _best_width(a_text: String, a_letters: float, a_look: TextLook) -> float:
	var one_line := a_look.size_of(a_text.replace("\n", " "))
	return maxf(sqrt(one_line.x * one_line.y * WIDER) * 1.1, SHORT_LINE) * a_letters


## Exactly as large as the words need, or at least as large as someone made it. It moves
## away from the tip rather than grow over its own tail.
func box_for(a_text: String, a_letters: float, a_look: TextLook) -> Rect2:
	var wanted := _smallest_for(a_text, a_letters, a_look)
	if sized:
		wanted = wanted.max(box.size)
	var middle := box.get_center()
	var gap := _gap_to_tip(box.size)
	if has_tail and gap > 0.0:
		var missing := minf(gap, SHORTEST_TAIL * unit) - _gap_to_tip(wanted)
		middle -= middle.direction_to(tip) * maxf(missing, 0.0)
	return Rect2(middle - wanted * 0.5, wanted)


## From the edge to the tip, if the bubble had this size.
func _gap_to_tip(size: Vector2) -> float:
	var way := (tip - box.get_center()).rotated(-angle)
	return way.length() - 1.0 / maxf((way.normalized() / (size * 0.5)).length(), 0.00001)


func box_dragged_to(place: Vector2) -> Rect2:
	var before := box
	var corner := turn() * box.position
	var size := (place - corner).rotated(-angle).max(Vector2.ONE * SMALLEST * unit)
	sized = true
	box = Rect2(box.position, size)
	size = size.max(smallest())
	box = before
	return Rect2(corner + (size * 0.5).rotated(angle) - size * 0.5, size)


func _smallest_for(a_text: String, a_letters: float, a_look: TextLook) -> Vector2:
	if a_text.strip_edges() == "":
		return EMPTY * unit
	return (a_look.size_of(laid(a_text, a_letters, a_look)) * a_letters + Vector2.ONE * ROOM_AROUND * 2.0 * unit) * ROOM[form]


# The tail; all places here are upright ones.

func _shows_tail() -> bool:
	return has_tail and not _is_in_body(when_upright(tip))


func _is_in_body(place: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(place, super._outline())


## The place on the edge in this direction, slightly inside.
func _edge_at(direction: float) -> Vector2:
	var middle := box.get_center()
	var way := Vector2.from_angle(direction) * box.size
	if form == Form.BOX:
		way *= 0.5 / maxf(absf(way.x) / box.size.x, absf(way.y) / box.size.y)
	else:
		way *= 0.5
	return middle + way * ROOTS[form]


func _direction_to(place: Vector2) -> float:
	return ((place - box.get_center()) / box.size.max(Vector2.ONE * 0.001)).angle()


func _root_direction() -> float:
	return _direction_to(when_upright(tip)) + lean


## Where the tail begins, on both sides.
func _roots() -> Array[Vector2]:
	var at := _root_direction()
	var along := (_edge_at(at + 0.05) - _edge_at(at - 0.05)).length() / 0.1
	var half := clampf(width * minf(box.size.x, box.size.y) * 0.5 / maxf(along, 0.001), 0.03, 1.2)
	return [_edge_at(at - half), _edge_at(at + half)]


## The middle of the tail when it is straight, and the way to its tip.
func _straight() -> Array[Vector2]:
	var from := _edge_at(_root_direction())
	return [(from + when_upright(tip)) * 0.5, when_upright(tip) - from]


## From one corner over the tip to the other. Both sides are bent alike and only meet at
## the tip, so the tail cannot cross itself.
func _tail() -> PackedVector2Array:
	var roots := _roots()
	var point := when_upright(tip)
	var straight := _straight()
	var out := (straight[1] * bend.x + straight[1].orthogonal() * bend.y) * 2.0
	var places := PackedVector2Array([box.get_center()])
	for i: int in TAIL_STEPS + 1:
		places.append(_on_curve(roots[0], (roots[0] + point) * 0.5 + out, point, float(i) / TAIL_STEPS))
	for i: int in range(TAIL_STEPS - 1, -1, -1):
		places.append(_on_curve(roots[1], (roots[1] + point) * 0.5 + out, point, float(i) / TAIL_STEPS))
	return places


static func _on_curve(from: Vector2, over: Vector2, to: Vector2, share: float) -> Vector2:
	return from.lerp(over, share).lerp(over.lerp(to, share), share)


## The bubble and its tail as one line.
func _outline() -> PackedVector2Array:
	var body := super()
	if not _shows_tail() or form == Form.CLOUD:
		return body
	var largest := body
	var size := 0.0
	for part: PackedVector2Array in Geometry2D.merge_polygons(body.slice(0, -1), _tail()):
		var around := Rect2(part[0], Vector2.ZERO)
		for place: Vector2 in part:
			around = around.expand(place)
		if around.get_area() > size:
			size = around.get_area()
			largest = part
	if largest[0] != largest[-1]:
		largest.append(largest[0])
	return largest


## A thought has small bubbles instead: middle and radius of each.
func _puffs() -> Array[Vector3]:
	var found: Array[Vector3] = []
	if not _shows_tail() or form != Form.CLOUD:
		return found
	var from := box.get_center() + (_edge_at(_root_direction()) - box.get_center()) / ROOTS[form]
	var point := when_upright(tip)
	var straight := _straight()
	var over := (from + point) * 0.5 + (straight[1] * bend.x + straight[1].orthogonal() * bend.y) * 2.0
	var length := from.distance_to(point)
	var count := clampi(roundi(length / maxf(_puff_size(0.0) * 2.0, 0.001)), 1, 6)
	for i: int in count:
		var share := (i + 1.0) / count
		var place := _on_curve(from, over, point, share)
		found.append(Vector3(place.x, place.y, _puff_size(share)))
	return found


func _puff_size(share: float) -> float:
	return width * minf(box.size.x, box.size.y) * lerpf(0.5, 0.18, share)


## Where the parts of the tail are on the layer; without a tail, only where one can pull
## one out.
func tail_places() -> Array[Vector2]:
	if not _shows_tail():
		return [turn() * Vector2(box.get_center().x, box.end.y)]
	var straight := _straight()
	var middle := straight[0] + straight[1] * bend.x + straight[1].orthogonal() * bend.y
	var roots := _roots()
	return [tip, turn() * middle, turn() * roots[0], turn() * roots[1]]


## Drags a part of the tail to this place on the layer. `near` is how close something
## has to come to snap.
func drag_tail(part: Part, to: Vector2, near: float) -> void:
	var here := when_upright(to)
	match part:
		Part.TIP:
			has_tail = not _is_in_body(here)
			tip = to
		Part.BEND:
			var straight := _straight()
			var length := maxf(straight[1].length(), 0.001)
			var off := here - straight[0]
			if off.length() < near:
				off = Vector2.ZERO
			bend = Vector2(off.dot(straight[1]), off.dot(straight[1].orthogonal())) / (length * length)
			bend = bend.clampf(-1.5, 1.5)
		Part.ROOT_A, Part.ROOT_B:
			var other := _direction_to(_roots()[1 if part == Part.ROOT_A else 0])
			var way := angle_difference(other, _direction_to(here))
			# The corners do not change places, and the tail stays narrower than the bubble.
			way = clampf(way, -2.4, -0.06) if part == Part.ROOT_A else clampf(way, 0.06, 2.4)
			var wide := _edge_at(other).distance_to(_edge_at(other + way))
			lean = clampf(angle_difference(_direction_to(when_upright(tip)), other + way * 0.5), -1.3, 1.3)
			width = wide / maxf(minf(box.size.x, box.size.y), 0.001)


# On the screen

func is_at(place: Vector2, reach: float) -> bool:
	var here := when_upright(place)
	return super(place, reach) or _puffs().any(func(puff: Vector3) -> bool:
		return here.distance_to(Vector2(puff.x, puff.y)) < puff.z + reach)


func _draw_inside() -> void:
	super()
	for puff: Vector3 in _puffs() if filled else []:
		_draw_filled(_circle(puff))


func _draw_lines() -> void:
	super()
	for puff: Vector3 in _puffs():
		_draw_line(_circle(puff))


func _circle(puff: Vector3) -> PackedVector2Array:
	var places := PackedVector2Array()
	for i: int in 25:
		places.append(Vector2(puff.x, puff.y) + Vector2.from_angle(i * TAU / 24.0) * puff.z)
	return places
