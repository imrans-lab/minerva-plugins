extends Control
## The ball that turns the camera of the pose editor. It always stands at the same place
## of the view and turns with it. Drag on it to turn the view; tap a letter to look from
## there; tap it elsewhere to turn the view by dragging anywhere, until the next tap.

const PoseBall = preload("pose_ball.gd")
const PoseMarks = preload("pose_marks.gd")

signal turned(by: Vector2)
signal side_wanted(yaw: float)
signal tapped

const DRAG_STARTS: float = 4.0
const LETTER_REACH: float = 17.0
const AXES: Array[Color] = [Color("e5484d"), Color("46a758"), Color("3e8ef7")]
## Where the person faces, and the person's own left and right.
const SIDES: Dictionary = {"F": 0.0, "L": PI * 0.5, "B": PI, "R": -PI * 0.5}

## Is the view turned by dragging anywhere?
var is_on: bool = false:
	set(value):
		is_on = value
		queue_redraw()
var view: Basis = Basis.IDENTITY:
	set(value):
		view = value
		queue_redraw()

var _from: Vector2 = Vector2.ZERO
var _last: Vector2 = Vector2.ZERO
var _is_down: bool = false
var _dragged: bool = false


func _gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_from = mouse.position
			_dragged = false
		elif _is_down and not _dragged:
			_tap(mouse.position)
		_is_down = button.pressed
		queue_redraw()
	elif button == null and _is_down:
		_dragged = _dragged or mouse.position.distance_to(_from) > DRAG_STARTS
		if _dragged:
			turned.emit(mouse.position - _last)
	if button == null or button.button_index == MOUSE_BUTTON_LEFT:
		_last = mouse.position


func _tap(at: Vector2) -> void:
	var found := ""
	for side: String in SIDES:
		if _place_of(side).distance_to(at) < LETTER_REACH and (found == "" or _depth_of(side) > _depth_of(found)):
			found = side
	if found == "":
		tapped.emit()
	elif _depth_of(found) > 0.995:
		side_wanted.emit(wrapf(SIDES[found] + PI, -PI, PI)) # Already there: to the other side.
	else:
		side_wanted.emit(SIDES[found])


func radius() -> float:
	return minf(size.x, size.y) * 0.5 - 15.0


func _way_of(side: String) -> Vector3:
	return view.inverse() * Vector3.BACK.rotated(Vector3.UP, SIDES[side])


func _depth_of(side: String) -> float:
	return _way_of(side).z


func _place_of(side: String) -> Vector2:
	var way := _way_of(side)
	return size * 0.5 + Vector2(way.x, -way.y) * radius()


func _draw() -> void:
	var middle := size * 0.5
	draw_circle(middle, radius() + 14.0, Color(PoseMarks.TINT, 0.55) if is_on else Color(0.12, 0.12, 0.12, 0.9 if _is_down else 0.6))
	draw_rings(self, middle, radius(), view)
	var sides := SIDES.keys()
	sides.sort_custom(func(a: String, b: String) -> bool: return _depth_of(a) < _depth_of(b))
	for side: String in sides:
		var near := _depth_of(side) > -0.05
		var at := _place_of(side)
		draw_circle(at, 13.0, Color("e8e8ee") if near else Color(0.45, 0.45, 0.5))
		var font := ThemeDB.fallback_font
		var wide := font.get_string_size(side, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_string(font, at + Vector2(-wide * 0.5, 6.0), side, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, PoseMarks.DARK)


## Three rings that turn with the view; what is behind is fainter.
static func draw_rings(on: Control, middle: Vector2, wide: float, seen: Basis) -> void:
	for axis: int in 3:
		var a: Vector3 = [Vector3.UP, Vector3.RIGHT, Vector3.RIGHT][axis]
		var b: Vector3 = [Vector3.BACK, Vector3.BACK, Vector3.UP][axis]
		var last := Vector3.ZERO
		for i: int in 73:
			var place := seen.inverse() * (a * cos(i * TAU / 72.0) + b * sin(i * TAU / 72.0))
			if i > 0:
				on.draw_line(middle + Vector2(last.x, -last.y) * wide, middle + Vector2(place.x, -place.y) * wide,
					Color(AXES[axis], 0.9 if place.z > 0.0 else 0.25), 3.0 if place.z > 0.0 else 1.5, true)
			last = place
