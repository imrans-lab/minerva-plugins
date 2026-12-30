extends Control
## What the pose editor draws over the person: the points to drag, the arrow for nearer
## and farther, and the gimbal while the camera is on.

const PoseBall = preload("pose_ball.gd")
const PoseBody = preload("pose_body.gd")
const PoseMarks = preload("pose_marks.gd")

const RADIUS: float = 8.0
const TINT: Color = Color("8f8af5")
const DARK: Color = Color("2b2b2b")
## The arrow, beside the point touched last.
const ARROW_AWAY: float = 52.0
const ARROW_HALF: float = 34.0
const ARROW_REACH: float = 18.0
## The padlock, beyond the arrow.
const LOCK_AWAY: float = 98.0
const LOCK_REACH: float = 20.0
const PINNED: Color = Color("f5a524")

var _places: Array[Vector2] = []
var _lit: int = -1
var _touched: int = -1
var _below: Vector2 = Vector2.INF
var _middle_x: float = 0.0
var _goes_deep: bool = false
var _turns: bool = false
var _pans: bool = false
var _view: Basis = Basis.IDENTITY
var _pins: Array[PoseBody.Point] = []
## The limb under the pen, from joint to joint, and its name.
var _link: PackedVector2Array = []
var _link_name: String = ""


func show_points(places: Array[Vector2], lit: int, touched: int, below: Vector2, middle_x: float, goes_deep: bool) -> void:
	_places = places
	_lit = lit
	_touched = touched
	_below = below
	# While the arrow is dragged it stays under the pen.
	if not (goes_deep and _goes_deep):
		_middle_x = middle_x
	_goes_deep = goes_deep
	queue_redraw()


func show_link(ends: PackedVector2Array, link_name: String) -> void:
	_link = ends
	_link_name = link_name
	queue_redraw()


func show_pins(pins: Array[PoseBody.Point]) -> void:
	_pins = pins
	queue_redraw()


func show_camera(turns: bool, pans: bool, view: Basis) -> void:
	_turns = turns
	_pans = pans
	_view = view
	queue_redraw()


## The middle of the arrow, on the side away from the body.
func arrow_place() -> Vector2:
	return _beside(ARROW_AWAY)


## The padlock, or Vector2.INF when this point cannot be pinned.
func lock_place() -> Vector2:
	return _beside(LOCK_AWAY) if _touched >= PoseBody.FIRST_PINNABLE else Vector2.INF


func _beside(away: float) -> Vector2:
	var at := _places[_touched]
	var side := 1.0 if at.x >= _middle_x else -1.0
	var most := at.x + side * (LOCK_AWAY + LOCK_REACH)
	if most > size.x or most < 0.0:
		side = -side
	return Vector2(at.x + side * away, clampf(at.y, ARROW_HALF + 20.0, size.y - ARROW_HALF - 20.0))


func is_on_lock(at: Vector2) -> bool:
	return _touched >= 0 and not _turns and not _pans and lock_place().distance_to(at) < LOCK_REACH


func is_on_arrow(at: Vector2) -> bool:
	if _touched < 0 or _turns or _pans:
		return false
	var off := (at - arrow_place()).abs()
	return off.x < ARROW_REACH and off.y < ARROW_HALF + 8.0


func _draw() -> void:
	if _turns or _pans:
		_draw_camera()
		return
	if _link.size() == 2:
		draw_line(_link[0], _link[1], Color(TINT, 0.75), 14.0, true)
	if _touched >= 0:
		_draw_depth()
	for i: int in _places.size():
		var is_lit := i == _lit
		draw_circle(_places[i], RADIUS * (1.6 if is_lit else 1.0), Color(TINT if is_lit else Color.WHITE, 0.9 if is_lit else 0.25))
		draw_arc(_places[i], RADIUS * (1.6 if is_lit else 1.0), 0.0, TAU, 28, Color.WHITE if is_lit or i != _touched else TINT, 2.0, true)
	for pin: PoseBody.Point in _pins:
		draw_arc(_places[pin], RADIUS + 4.0, 0.0, TAU, 28, PINNED, 3.0, true)
		_draw_lock(_places[pin] + Vector2(-17.0, -13.0), 0.7, true)
	if _link.size() == 2:
		_write(_link_name, (_link[0] + _link[1]) * 0.5 + Vector2(0.0, -24.0), Color.WHITE)
	if _lit >= 0:
		_write(PoseBody.NAMES[_lit], _places[_lit] + Vector2(0.0, -24.0), Color.WHITE)


func _draw_depth() -> void:
	draw_dashed_line(_places[_touched], _below, Color(TINT, 0.7), 1.5, 6.0)
	draw_set_transform(_below, 0.0, Vector2(1.0, 0.4))
	draw_arc(Vector2.ZERO, 12.0, 0.0, TAU, 28, TINT, 2.0, true)
	draw_set_transform(Vector2.ZERO)
	var at := arrow_place()
	var ink := Color.WHITE if _goes_deep else TINT
	draw_line(at - Vector2(0.0, ARROW_HALF), at + Vector2(0.0, ARROW_HALF), DARK, 9.0)
	draw_line(at - Vector2(0.0, ARROW_HALF - 6.0), at + Vector2(0.0, ARROW_HALF - 8.0), ink, 4.0)
	# The nearer end is the larger one.
	for end: Array in [[-1.0, 7.0], [1.0, 12.0]]:
		var tip := at + Vector2(0.0, ARROW_HALF * end[0])
		var wide: float = end[1]
		draw_colored_polygon([tip + Vector2(0.0, wide * 0.7 * end[0]), tip + Vector2(wide, -wide * 0.7 * end[0]), tip + Vector2(-wide, -wide * 0.7 * end[0])], ink)
	_write("farther", at - Vector2(0.0, ARROW_HALF + 14.0), ink, 13)
	_write("nearer", at + Vector2(0.0, ARROW_HALF + 24.0), ink, 13)
	if _touched >= PoseBody.FIRST_PINNABLE:
		var is_pinned := _touched in _pins
		draw_circle(lock_place(), LOCK_REACH - 2.0, Color(DARK, 0.85))
		_draw_lock(lock_place(), 1.0, is_pinned)
		_write("pinned" if is_pinned else "pin", lock_place() + Vector2(0.0, 32.0), PINNED if is_pinned else TINT, 13)


func _draw_lock(at: Vector2, scale_by: float, is_closed: bool) -> void:
	var ink := PINNED if is_closed else TINT
	draw_set_transform(at, 0.0, Vector2.ONE * scale_by)
	draw_rect(Rect2(-7.0, -2.0, 14.0, 11.0), ink)
	var hinge := Vector2(0.0, -3.0) if is_closed else Vector2(4.0, -5.0)
	draw_arc(hinge, 5.0, PI, TAU, 14, ink, 2.5, true)
	draw_line(hinge + Vector2(-5.0, 0.0), Vector2(hinge.x - 5.0, -1.0), ink, 2.5)
	if is_closed:
		draw_line(hinge + Vector2(5.0, 0.0), Vector2(5.0, -1.0), ink, 2.5)
	draw_set_transform(Vector2.ZERO)


## Three rings that turn with the view.
func _draw_camera() -> void:
	var middle := size * 0.5
	if _turns:
		PoseBall.draw_rings(self, middle, minf(size.x, size.y) * 0.42, _view)
	_write("Camera: drag to turn the view" if _turns else "Camera: drag to move the view", Vector2(middle.x, 26.0), Color.WHITE)


func _write(what: String, at: Vector2, ink: Color, letters: int = 16) -> void:
	var font := ThemeDB.fallback_font
	var wide := font.get_string_size(what, HORIZONTAL_ALIGNMENT_LEFT, -1, letters).x
	var from := Vector2(clampf(at.x - wide * 0.5, 4.0, maxf(size.x - wide - 4.0, 4.0)), maxf(at.y, letters + 2.0))
	draw_string_outline(font, from, what, HORIZONTAL_ALIGNMENT_LEFT, -1, letters, 6, DARK)
	draw_string(font, from, what, HORIZONTAL_ALIGNMENT_LEFT, -1, letters, ink)
