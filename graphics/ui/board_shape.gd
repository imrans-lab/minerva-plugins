extends "board_figure.gd"
## A box, ellipse, diamond, cloud or underline with a text in its middle.

const BoardShape = preload("board_shape.gd")

enum Form { BOX, ELLIPSE, DIAMOND, CLOUD, UNDERLINE, BURST }

const NAMES: Array[String] = ["box", "ellipse", "diamond", "cloud", "underline", "burst"]
const ROUND_STEPS: int = 6
const ELLIPSE_STEPS: int = 64
const CLOUD_STEPS: int = 96
## A multiple of 4, so that the middle of each side is the top of a puff.
const CLOUD_PUFFS: int = 8
const PUFF_DEPTH: float = 0.16
const SPIKES: int = 15
## How long the spikes of a burst are, one after the other.
const SPIKE_DEPTHS: Array[float] = [0.24, 0.15, 0.28, 0.19]
## How much larger than its text each form must be, because the text sits in a box inside.
const ROOM: Array[float] = [1.0, 1.42, 2.0, 1.55, 1.0, 1.75]
## A fill without a colour of its own is the colour of the line, this strong.
const FILL_STRENGTH: float = 0.22
## Space around the text, in screen pixels at the zoom where it was drawn.
const PADDING: float = 14.0
const SMALLEST: float = 8.0

var form: Form = Form.BOX
var box: Rect2 = Rect2():
	set(value):
		box = value
		preview(Transform2D.IDENTITY)
		queue_redraw()
var filled: bool = false
## See-through black stands for the colour of the line.
var fill: Color = Color.TRANSPARENT:
	set(value):
		fill = value
		queue_redraw()
## Connection points someone added.
var added: Array[Vector2] = []
## Which way it grows with its text: 1 right, -1 left, 0 both. A subtopic grows away
## from its topic.
var grows: int = 0


func _init() -> void:
	super()
	add_to_group("attachable")


func kind() -> String:
	return NAMES[form]


func upright_box() -> Rect2:
	return box.grow(line_width() * 0.5)


func is_at(place: Vector2, reach: float) -> bool:
	var here := when_upright(place)
	return (_whole_box().grow(reach).has_point(here) and (filled and surrounds(place)
		or _is_label_at(here, reach) or _is_line_at(_outline(), here, here, reach)))


## With everything that sticks out of its frame.
func _whole_box() -> Rect2:
	return upright_box()


func surrounds(place: Vector2) -> bool:
	var here := when_upright(place)
	return box.has_point(here) if form == Form.UNDERLINE else Geometry2D.is_point_in_polygon(here, _outline())


func is_touched_by(from: Vector2, to: Vector2, radius: float) -> bool:
	var a := when_upright(from)
	var b := when_upright(to)
	return (_is_line_at(_outline(), a, b, radius) or filled and surrounds(to)
		or text != "" and Rect2(a, Vector2.ZERO).expand(b).grow(radius).intersects(label_box()))


func copy(change: Transform2D, alpha: float) -> BoardItem:
	var other := _blank()
	other.form = form
	other.filled = filled
	other.fill = Color(fill_shown(), fill_shown().a * alpha) if alpha < 1.0 else fill
	other.added = added.duplicate()
	other.grows = grows
	other.box = changed_box(change, box)
	other.angle = angle + change.get_rotation()
	return _copy_figure(other, change, alpha)


func _blank() -> BoardShape:
	return BoardShape.new()


## What dragging one of its handles may change, and Undo has to get back.
func drag_values() -> Dictionary:
	return {"box": box}


func fill_shown() -> Color:
	return fill if fill != Color.TRANSPARENT else Color(color, FILL_STRENGTH)


func _faded_fill() -> Color:
	return Color(fill_shown(), fill_shown().a * _part_fade())


func label_place() -> Vector2:
	return box.get_center()


## At least so large that the text fits.
func fit_text() -> void:
	box = box_for(text, letters, look)


## The box it needs for this text.
func box_for(a_text: String, a_letters: float, a_look: TextLook) -> Rect2:
	var wanted := box.size.max(_smallest_for(a_text, a_letters, a_look))
	var middle := box.get_center() + Vector2((wanted.x - box.size.x) * grows * 0.5, 0.0).rotated(angle)
	return Rect2(middle - wanted * 0.5, wanted)


## The box when its far corner is dragged to this place on its layer; the first corner stays.
func box_dragged_to(place: Vector2) -> Rect2:
	var corner := turn() * box.position
	var size := (place - corner).rotated(-angle).max(smallest())
	return Rect2(corner + (size * 0.5).rotated(angle) - size * 0.5, size)


func smallest() -> Vector2:
	return _smallest_for(text, letters, look)


func _smallest_for(a_text: String, a_letters: float, a_look: TextLook) -> Vector2:
	if a_text == "":
		return Vector2.ONE * SMALLEST * unit
	var padding := Vector2(PADDING, PADDING * (0.3 if form == Form.UNDERLINE else 1.0)) * 2.0 * unit
	return (a_look.size_of(a_text) * a_letters + padding) * ROOM[form]


func spots() -> PackedVector2Array:
	var all := super()
	if form == Form.UNDERLINE:
		all = [Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	all.append_array(added)
	return all


func way_from(spot: Vector2) -> Vector2:
	if form == Form.UNDERLINE and spot.x in [0.0, 1.0]:
		return Vector2(spot.x * 2.0 - 1.0, 0.0)
	return super(spot)


func side_toward(shown: Rect2, outside: Vector2, only_sideways: bool) -> Vector2:
	if form == Form.UNDERLINE:
		return Vector2(1.0 if outside.x >= shown.get_center().x else 0.0, 1.0)
	return super(shown, outside, only_sideways)


## The place on its edge nearest to this one, as a connection point.
func spot_on_edge(place: Vector2) -> Vector2:
	place = when_upright(place)
	var line := _outline()
	var nearest := line[0]
	for i: int in range(1, line.size()):
		var here := Geometry2D.get_closest_point_to_segment(place, line[i - 1], line[i])
		if here.distance_to(place) < nearest.distance_to(place):
			nearest = here
	return (nearest - upright_box().position) / upright_box().size


func edge_toward(shown: Rect2, outside: Vector2) -> Vector2:
	if form == Form.BOX:
		return super(shown, outside)
	if form == Form.UNDERLINE:
		return place_of(side_toward(shown, outside, true), shown)
	var way := outside - shown.get_center()
	var share := way / (shown.size * 0.5).max(Vector2.ONE * 0.001)
	var far := absf(share.x) + absf(share.y) if form == Form.DIAMOND else share.length()
	if form == Form.CLOUD:
		far /= _puff(share.angle())
	return shown.get_center() + way / maxf(far, 1.0)


## How far out the cloud reaches in this direction, 1 at the top of a puff.
func _puff(angle: float) -> float:
	return 1.0 - PUFF_DEPTH + PUFF_DEPTH * absf(cos(angle * CLOUD_PUFFS * 0.5))


func _outline() -> PackedVector2Array:
	var places := PackedVector2Array()
	var middle := box.get_center()
	var half := box.size * 0.5
	match form:
		Form.BOX:
			var corner := minf(minf(half.x, half.y) * 0.3, 14.0 * unit)
			for quarter: int in 4:
				var way := Vector2(1, 1) if quarter == 0 else Vector2(-1, 1) if quarter == 1 \
					else Vector2(-1, -1) if quarter == 2 else Vector2(1, -1)
				for i: int in ROUND_STEPS + 1:
					places.append(middle + way * (half - Vector2.ONE * corner)
						+ Vector2.from_angle((quarter + float(i) / ROUND_STEPS) * PI * 0.5) * corner)
		Form.ELLIPSE:
			for i: int in ELLIPSE_STEPS:
				places.append(middle + Vector2.from_angle(i * TAU / ELLIPSE_STEPS) * half)
		Form.DIAMOND:
			places = [middle + Vector2(half.x, 0), middle + Vector2(0, half.y),
				middle - Vector2(half.x, 0), middle - Vector2(0, half.y)]
		Form.CLOUD:
			for i: int in CLOUD_STEPS:
				var angle := i * TAU / CLOUD_STEPS
				places.append(middle + Vector2.from_angle(angle) * half * _puff(angle))
		Form.BURST:
			for i: int in SPIKES * 2:
				var out := 1.0 if i % 2 == 0 else 1.0 - SPIKE_DEPTHS[i / 2 % SPIKE_DEPTHS.size()]
				places.append(middle + Vector2.from_angle((i + 0.5) * PI / SPIKES) * half * out)
		Form.UNDERLINE:
			return [Vector2(box.position.x, box.end.y), box.end]
	places.append(places[0])
	return places


func _draw_inside() -> void:
	if box.size.x <= 0.0 or box.size.y <= 0.0:
		return
	if filled:
		var places := _outline()
		if form == Form.UNDERLINE:
			_inside.draw_rect(box, _faded_fill())
		else:
			_draw_filled(places)


func _draw_lines() -> void:
	if box.size.x > 0.0 and box.size.y > 0.0:
		_draw_line(_outline())


## The inside of a closed line.
func _draw_filled(places: PackedVector2Array) -> void:
	var corners := places.slice(0, -1)
	var triangles := Geometry2D.triangulate_polygon(corners)
	if not triangles.is_empty():
		RenderingServer.canvas_item_add_triangle_array(_inside.get_canvas_item(), triangles, corners, PackedColorArray([_faded_fill()]))
