extends "board_item.gd"
## A stroke kept as pen samples. Each new sample draws only its own piece, so a
## long stroke costs no more per sample than a short one.

const PenSample = preload("pen_sample.gd")
const PenStroke = preload("stroke.gd")
const StrokeRibbon = preload("stroke_ribbon.gd")

const USUAL_THICKNESS: float = 18.0
## Share of the thickness that the lightest touch draws.
const LIGHTEST: float = 1.0 / 12.0
const PIECES_PER_ITEM: int = 256
## Halvings when looking for the eraser's edge: finer than a hundredth of a pixel.
const EDGE_STEPS: int = 12

const INK: ShaderMaterial = preload("ink.tres")

var samples: Array[PenSample] = []
## Width at full pressure, in screen pixels at the zoom where it was drawn.
var thickness: float = USUAL_THICKNESS:
	set(value):
		if value != thickness:
			thickness = value
			if not samples.is_empty():
				_draw_whole()
## Everything the stroke covers, to skip strokes the eraser is nowhere near.
var _covers: Rect2 = Rect2()
var _items: Array[RID] = []
var _pieces: int = 0
## See `packed`; a finished stroke never changes.
var _packed: String = ""


static func from_samples(from: Array[PenSample], in_color: Color, how_thick: float) -> PenStroke:
	var stroke := PenStroke.new()
	stroke.color = in_color
	stroke.thickness = how_thick
	stroke.samples = from
	stroke._draw_whole()
	return stroke


func add_sample(sample: PenSample) -> void:
	# A press carries no pressure, so the start is drawn with the first movement.
	if samples.size() == 1:
		samples[0].pressure = sample.pressure
		_draw_dot(samples[0])
	samples.append(sample)
	if samples.size() > 1:
		_draw_piece(samples[-2], sample)


## Its samples for a file: x, y, pressure and unit of each, as they are in memory.
func packed() -> String:
	if _packed == "":
		var numbers := PackedFloat64Array()
		numbers.resize(samples.size() * 4)
		for i: int in samples.size():
			var sample := samples[i]
			numbers[i * 4] = sample.position.x
			numbers[i * 4 + 1] = sample.position.y
			numbers[i * 4 + 2] = sample.pressure
			numbers[i * 4 + 3] = sample.unit
		_packed = Marshalls.raw_to_base64(numbers.to_byte_array())
	return _packed


func unpack(from: String) -> void:
	var numbers := Marshalls.base64_to_raw(from).to_float64_array()
	samples = []
	for i: int in range(0, numbers.size() - 3, 4):
		var sample := PenSample.new(Vector2(numbers[i], numbers[i + 1]), numbers[i + 2], Vector2.ZERO, false, 0)
		sample.unit = numbers[i + 3]
		samples.append(sample)
	_draw_whole()


## A tap without movement still leaves a dot.
func finish() -> void:
	_packed = ""
	if samples.size() == 1:
		samples[0].pressure = maxf(samples[0].pressure, 0.3)
	_draw_whole()


## The same stroke moved or resized, and `alpha` times as strong.
func copy(change: Transform2D, alpha: float) -> BoardItem:
	var moved := samples
	if change != Transform2D.IDENTITY:
		moved = [] as Array[PenSample]
		for sample: PenSample in samples:
			var there := sample.between(sample, 0.0)
			there.position = change * there.position
			there.unit *= change.get_scale().x
			moved.append(there)
	return from_samples(moved, Color(color, color.a * alpha), thickness)


## Is there ink within `reach` of this place?
func is_at(place: Vector2, reach: float) -> bool:
	if not is_near(place, place, reach):
		return false
	for i: int in samples.size():
		var nearest := Geometry2D.get_closest_point_to_segment(
			place, samples[maxi(i - 1, 0)].position, samples[i].position)
		if nearest.distance_to(place) < reach + _width(samples[i]) * 0.5:
			return true
	return false


func _draws_with_children() -> bool:
	return true


func kind() -> String:
	return "drawing"


func upright_box() -> Rect2:
	return _covers


## The same stroke as shorter sample lists; neighbours share their end sample.
func in_parts(size: int) -> Array[Array]:
	var parts: Array[Array] = []
	for start: int in range(0, samples.size() - 1, size):
		parts.append(samples.slice(start, start + size + 1))
	return parts


## What is left after a round eraser went from `from` to `to`: a list of sample
## lists, or null when the eraser did not touch this stroke.
func cut(from: Vector2, to: Vector2, radius: float) -> Variant:
	if not is_near(from, to, radius):
		return null
	var left: Array[Array] = []
	var run: Array[PenSample] = []
	var touched := false
	if not _is_touched(samples[0], from, to, radius):
		run.append(samples[0])
	for i: int in range(1, samples.size()):
		var a := samples[i - 1]
		var b := samples[i]
		var nearest := Geometry2D.get_closest_points_between_segments(a.position, b.position, from, to)
		var reach := radius + maxf(_width(a), _width(b)) * 0.5
		if nearest[0].distance_squared_to(nearest[1]) >= reach * reach:
			run.append(b)
			continue
		var length := a.position.distance_to(b.position)
		var middle := a.position.distance_to(nearest[0]) / length if length > 0.0 else 0.0
		var deepest := a.between(b, middle)
		if not _is_touched(deepest, from, to, radius):
			run.append(b)
			continue
		touched = true
		if not run.is_empty():
			run.append(_edge(a, deepest, from, to, radius))
			left.append(run)
			run = []
		if not _is_touched(b, from, to, radius):
			run.append(_edge(b, deepest, from, to, radius))
			run.append(b)
	if not run.is_empty():
		left.append(run)
	return left if touched or _is_touched(samples[0], from, to, radius) else null


## The last untouched place on the way from an untouched to a touched sample.
func _edge(clear: PenSample, touched: PenSample, from: Vector2, to: Vector2, radius: float) -> PenSample:
	var low := 0.0
	var high := 1.0
	for _step: int in EDGE_STEPS:
		var middle := (low + high) * 0.5
		if _is_touched(clear.between(touched, middle), from, to, radius):
			high = middle
		else:
			low = middle
	return clear.between(touched, low)


func _is_touched(sample: PenSample, from: Vector2, to: Vector2, radius: float) -> bool:
	var nearest := Geometry2D.get_closest_point_to_segment(sample.position, from, to)
	return nearest.distance_to(sample.position) < radius + _width(sample) * 0.5


func _draw_piece(from: PenSample, to: PenSample) -> void:
	var along := to.position - from.position
	if along.length_squared() > 0.0001:
		var side := along.normalized().orthogonal() * 0.5
		var points := PackedVector2Array([
			from.position + side * _width(from), to.position + side * _width(to),
			to.position - side * _width(to), from.position - side * _width(from)])
		RenderingServer.canvas_item_add_triangle_array(
			_item(), PackedInt32Array([0, 1, 2, 0, 2, 3]), points, PackedColorArray([Color.WHITE]))
	_draw_dot(to)


func _draw_dot(sample: PenSample) -> void:
	var around := Rect2(sample.position, Vector2.ZERO).grow(_width(sample) * 0.5)
	_covers = _covers.merge(around) if _covers.has_area() else around
	RenderingServer.canvas_item_add_circle(
		_item(), sample.position, _width(sample) * 0.5, Color.WHITE)


func _width(sample: PenSample) -> float:
	return thickness * lerpf(LIGHTEST, 1.0, clampf(sample.pressure, 0.0, 1.0)) * sample.unit


## Draws a finished stroke as one mesh: far cheaper to show than its pieces.
func _draw_whole() -> void:
	_free_items()
	_pieces = 0
	_covers = Rect2()
	var ribbon := StrokeRibbon.new()
	for sample: PenSample in samples:
		var width := _width(sample)
		var around := Rect2(sample.position, Vector2.ZERO).grow(width * 0.5)
		_covers = _covers.merge(around) if _covers.has_area() else around
		ribbon.add(sample.position, width, sample.unit)
	ribbon.finish()
	RenderingServer.canvas_item_add_triangle_array(
		_item(), ribbon.indices, ribbon.points, PackedColorArray([Color.WHITE]), ribbon.outward)


func _item() -> RID:
	if _pieces % PIECES_PER_ITEM == 0:
		var item := RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(item, get_canvas_item())
		RenderingServer.canvas_item_set_material(item, INK.get_rid())
		_items.append(item)
	_pieces += 1
	return _items[-1]


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_free_items()


func _free_items() -> void:
	for item: RID in _items:
		RenderingServer.free_rid(item)
	_items.clear()
