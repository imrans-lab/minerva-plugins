extends Control
## Poses a person in 3D, over the whole pane. The pen moves points and limbs of the body.
## The camera moves only by the ball, hand and zoom at the right of the view, or while one
## of them is on, so the two never mix.

const PoseBall = preload("pose_ball.gd")
const PoseBody = preload("pose_body.gd")
const PoseEditor = preload("pose_editor.gd")
const PoseFigure = preload("pose_figure.gd")
const PoseMarks = preload("pose_marks.gd")
const PoseStarts = preload("pose_starts.gd")

## The person is ready for the board, seen like this. `flat` are the 18 joints in metres
## from the hips.
signal finished(changes: Dictionary)

## On the screen.
const REACH: float = 34.0
## A limb is grabbed this near to it, but not right beside its joints.
const LINK_REACH: float = 14.0
const JOINT_SHARE: float = 0.28
const JOINT_REACH_MOST: float = 24.0
const DRAG_STARTS: float = 3.0
const USUAL_YAW: float = 0.45
const USUAL_PITCH: float = 0.16
const USUAL_DISTANCE: float = 4.0
const USUAL_TARGET: Vector3 = Vector3(0.0, 0.88, 0.0)
const NEAREST: float = 0.8
const FARTHEST: float = 12.0
const ZOOM_STEP: float = 1.15
const TURN_PER_PIXEL: float = 0.008
const STEEPEST: float = 1.5
const MOST_STEPS: int = 100
## The ball, as a share of the view, and its smallest and largest size.
const BALL_SHARE: float = 0.27
const BALL_SMALLEST: float = 124.0
const BALL_LARGEST: float = 200.0

var body: PoseBody = PoseBody.new()
var yaw: float = USUAL_YAW
var pitch: float = USUAL_PITCH
var distance: float = USUAL_DISTANCE
var target: Vector3 = USUAL_TARGET

var _undo: Array[PoseBody] = []
var _redo: Array[PoseBody] = []
var _before: PoseBody = null
## The point under the pen, the one touched last, or -1.
var _hovered: int = -1
var _touched: int = -1
## The limb under the pen as limb * 2, plus 1 for its lower half, or -1; and where it is
## grabbed.
var _link: int = -1
var _grabbed: Vector3 = Vector3.ZERO
var _is_down: bool = false
var _moved: bool = false
## Does the drag go nearer and farther instead of across?
var _goes_deep: bool = false
var _from: Vector2 = Vector2.ZERO
var _last: Vector2 = Vector2.ZERO
## Panning with the middle mouse button.
var _pans: bool = false
## A drag that began on the hand button.
var _pan_from: Vector2 = Vector2.ZERO
var _button_pans: bool = false
var _pan_was_on: bool = false

@onready var _camera: Camera3D = %PoseCamera
@onready var _marks: PoseMarks = %PoseMarks


func _ready() -> void:
	%PoseDone.pressed.connect(func() -> void:
		visible = false
		finished.emit({"body": body, "view": [yaw, pitch, distance, target], "flat": _flat(),
			"unseen": PoseFigure.unseen_of(body, _camera.position - body.neck())}))
	%PoseCancel.pressed.connect(func() -> void: visible = false)
	%PoseMirror.pressed.connect(func() -> void: _put(body.mirrored()))
	var starts: PopupMenu = %PoseStarts.get_popup()
	starts.add_theme_constant_override("v_separation", 14) # Room for a pen.
	for start: String in PoseStarts.NAMES:
		starts.add_item(start)
	starts.index_pressed.connect(func(index: int) -> void: _put(PoseStarts.make(PoseStarts.NAMES[index])))
	%Ball.turned.connect(_turn_view)
	%Ball.side_wanted.connect(_look_from)
	%Ball.tapped.connect(func() -> void:
		%Ball.is_on = not %Ball.is_on
		%PosePan.button_pressed = false
		_show())
	%PosePan.toggled.connect(func(on: bool) -> void:
		%Ball.is_on = %Ball.is_on and not on
		_show())
	%PosePan.gui_input.connect(_on_pan_button_input)
	%PoseResetView.pressed.connect(_reset_view)
	%PoseZoom.pressed.connect(_zoom_to.bind(USUAL_DISTANCE))
	%PoseZoomSteps.stepped.connect(func(way: int) -> void: _zoom_to(distance * pow(ZOOM_STEP, -way)))
	%PoseUndo.pressed.connect(undo)
	_marks.gui_input.connect(_on_input)
	_marks.resized.connect(func() -> void:
		var wide := clampf(minf(_marks.size.x, _marks.size.y) * BALL_SHARE, BALL_SMALLEST, BALL_LARGEST)
		%Ball.custom_minimum_size = Vector2.ONE * wide
		_show())
	_add_floor()


## Opens it with this body, seen from this view.
func open(now: PoseBody, view: Array = []) -> void:
	visible = true
	body = now
	_undo.clear()
	_redo.clear()
	_touched = -1
	_hovered = -1
	_link = -1
	if view.is_empty():
		view = [USUAL_YAW, USUAL_PITCH, USUAL_DISTANCE, USUAL_TARGET]
	yaw = view[0]
	pitch = view[1]
	distance = view[2]
	target = view[3]
	%Ball.is_on = false
	%PosePan.button_pressed = false
	_show.call_deferred()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not is_visible_in_tree() or key == null or not key.pressed or key.echo or not key.is_command_or_control_pressed():
		return
	# Another pane may be where one types now.
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and not get_parent().is_ancestor_of(focused):
		return
	if key.keycode == KEY_Z and key.shift_pressed or key.keycode == KEY_Y:
		redo()
	elif key.keycode == KEY_Z:
		undo()
	else:
		return
	get_viewport().set_input_as_handled()


func undo() -> bool:
	if _undo.is_empty() or _is_down:
		return false
	_redo.append(body)
	body = _undo.pop_back()
	_show()
	return true


func redo() -> bool:
	if _redo.is_empty() or _is_down:
		return false
	_undo.append(body)
	body = _redo.pop_back()
	_show()
	return true


func _flat() -> PackedVector2Array:
	_show()
	var from := on_screen(body.hips)
	var scale_by := _metres_per_pixel(body.hips)
	var places := PackedVector2Array()
	for joint: Vector3 in PoseFigure.joints_of(body):
		places.append((on_screen(joint) - from) * scale_by)
	return places


## Where a point is on the screen of the editor.
func on_screen(place: Vector3) -> Vector2:
	return _camera.unproject_position(place)


func _put(now: PoseBody) -> void:
	_keep(body)
	body = now
	_touched = -1
	_show()


func _keep(before: PoseBody) -> void:
	_undo.append(before)
	if _undo.size() > MOST_STEPS:
		_undo.pop_front()
	_redo.clear()


func _is_camera_on() -> bool:
	return %Ball.is_on or %PosePan.button_pressed


func _on_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var at := mouse.position
	var button := event as InputEventMouseButton
	if button != null and button.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if button.pressed and not _is_down:
			_zoom_to(distance * (1.0 / 1.1 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1))
	elif button != null and button.button_index == MOUSE_BUTTON_MIDDLE:
		_pans = button.pressed and not _is_down
	elif button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_press(at)
		elif _is_down:
			_drag(at)
			_let_go()
	elif button == null and _pans:
		_pan(at - _last)
	elif button == null and _is_down:
		_drag(at)
	elif button == null and not _is_camera_on():
		_find(at)
		_show_marks()
	_last = at


func _press(at: Vector2) -> void:
	_from = at
	_moved = false
	if _is_camera_on():
		_is_down = true
		return
	if _marks.is_on_lock(at):
		_keep(body)
		body = body.with_pin(_touched, _touched not in body.pins)
		_show()
		return
	_goes_deep = _marks.is_on_arrow(at)
	_find(at)
	if not _goes_deep:
		# Beside every point and limb nothing happens.
		if _hovered < 0 and _link < 0:
			return
		_touched = _hovered
	_is_down = true
	_before = body
	_show_marks()


func _drag(at: Vector2) -> void:
	if %Ball.is_on:
		_turn_view(at - _last)
		return
	if %PosePan.button_pressed:
		_pan(at - _last)
		return
	_moved = _moved or at.distance_to(_from) > DRAG_STARTS
	if not _moved:
		return
	if _link >= 0:
		body = _before.swung(_link / 2, _link % 2 == 1, _grabbed, _grabbed + _across(at, _grabbed) - _across(_from, _grabbed), _camera.basis.z)
		_show()
		return
	var place := _before.place(_touched)
	if _goes_deep:
		# Down on the screen is nearer, as things on a floor are.
		body = _before.dragged(_touched, place + _camera.basis.z * (at.y - _from.y) * _metres_per_pixel(place), Vector3.ZERO)
	else:
		body = _before.dragged(_touched, place + _across(at, place) - _across(_from, place), _camera.basis.z)
	_show()


func _let_go() -> void:
	_is_down = false
	if _before != null and _moved:
		_keep(_before)
	_before = null
	_goes_deep = false
	_show()


## The place under the pen, as far away as `through`.
func _across(at: Vector2, through: Vector3) -> Vector3:
	var found: Variant = Plane(_camera.basis.z, through).intersects_ray(
		_camera.project_ray_origin(at), _camera.project_ray_normal(at))
	return found if found != null else through


func _metres_per_pixel(place: Vector3) -> float:
	var away := (_camera.position - place).dot(_camera.basis.z)
	return 2.0 * maxf(away, 0.1) * tan(deg_to_rad(_camera.fov) * 0.5) / _marks.size.y


## Finds what the pen would grab: a point, or a limb between its joints.
func _find(at: Vector2) -> void:
	_hovered = -1
	_link = -1
	if _marks.is_on_arrow(at) or _marks.is_on_lock(at):
		return
	_hovered = _point_at(at)
	var nearest := LINK_REACH
	for link: int in 8:
		var ends := _link_ends(body, link)
		var a := on_screen(ends[0])
		var b := on_screen(ends[1])
		var place := Geometry2D.get_closest_point_to_segment(at, a, b)
		var joint := minf(a.distance_to(b) * JOINT_SHARE, JOINT_REACH_MOST)
		var is_point_nearer := _hovered >= 0 and on_screen(body.place(_hovered)).distance_to(at) < joint
		if place.distance_to(at) < nearest and not is_point_nearer and minf(place.distance_to(a), place.distance_to(b)) >= joint:
			nearest = place.distance_to(at)
			_link = link
			_grabbed = ends[0].lerp(ends[1], place.distance_to(a) / a.distance_to(b))
	if _link >= 0:
		_hovered = -1


static func _link_ends(of: PoseBody, link: int) -> PackedVector3Array:
	var limb := link / 2
	return [of.middles[limb], of.ends[limb]] if link % 2 == 1 else [of.root(limb), of.middles[limb]]


func _point_at(at: Vector2) -> int:
	var found := -1
	var nearest := REACH
	for point: int in PoseBody.Point.size():
		var far := on_screen(body.place(point)).distance_to(at)
		if far < nearest:
			nearest = far
			found = point
	return found


func _turn_view(by: Vector2) -> void:
	yaw = wrapf(yaw - by.x * TURN_PER_PIXEL, -PI, PI)
	pitch = clampf(pitch + by.y * TURN_PER_PIXEL, -STEEPEST, STEEPEST)
	_show()


## Like the hand of the board: a drag from it moves the view, a tap turns it on or off.
func _on_pan_button_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	var button := event as InputEventMouseButton
	if mouse == null:
		return
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_pan_from = mouse.position
			_button_pans = false
			_pan_was_on = %PosePan.button_pressed
		elif _button_pans:
			_button_pans = false
			%PosePan.set_pressed.call_deferred(_pan_was_on)
	elif button == null and mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if not _button_pans and mouse.position.distance_to(_pan_from) > PoseBall.DRAG_STARTS:
			_button_pans = true
		if _button_pans:
			_pan(mouse.position - _pan_from)
			_pan_from = mouse.position


func _pan(by: Vector2) -> void:
	target += (_camera.basis.y * by.y - _camera.basis.x * by.x) * _metres_per_pixel(target)
	_show()


func _zoom_to(wanted: float) -> void:
	distance = clampf(wanted, NEAREST, FARTHEST)
	_show()


func _look_from(from: float) -> void:
	yaw = from
	pitch = 0.05
	_show()


func _reset_view() -> void:
	yaw = USUAL_YAW
	pitch = USUAL_PITCH
	distance = USUAL_DISTANCE
	target = USUAL_TARGET
	_show()


func _show() -> void:
	if not is_node_ready() or _marks.size.y < 1.0:
		return
	_camera.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch)
	_camera.position = target + _camera.basis.z * distance
	%PoseFigure.show_body(body)
	%PoseUndo.disabled = _undo.is_empty()
	_show_marks()


func _show_marks() -> void:
	var places: Array[Vector2] = []
	for point: int in PoseBody.Point.size():
		places.append(on_screen(body.place(point)))
	var below := Vector2.INF
	if _touched >= 0:
		var place := body.place(_touched)
		below = on_screen(Vector3(place.x, 0.0, place.z))
	_marks.show_points(places, _touched if _is_down and not _is_camera_on() else _hovered, _touched, below, on_screen(body.hips).x, _goes_deep)
	_marks.show_pins(body.pins)
	if _link >= 0 and not _is_camera_on():
		var ends := _link_ends(body, _link)
		_marks.show_link([on_screen(ends[0]), on_screen(ends[1])], PoseBody.LINK_NAMES[_link])
	else:
		_marks.show_link([], "")
	_marks.show_camera(%Ball.is_on, %PosePan.button_pressed, _camera.basis)
	%Ball.view = _camera.basis


func _add_floor() -> void:
	var lines := ImmediateMesh.new()
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.vertex_color_use_as_albedo = true
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lines.surface_begin(Mesh.PRIMITIVE_LINES, ink)
	for i: int in range(-8, 9):
		lines.surface_set_color(Color(1.0, 1.0, 1.0, 0.45 if i == 0 else 0.16))
		for ends: Array in [[Vector3(i * 0.25, 0.002, -2.0), Vector3(i * 0.25, 0.002, 2.0)],
				[Vector3(-2.0, 0.002, i * 0.25), Vector3(2.0, 0.002, i * 0.25)]]:
			lines.surface_add_vertex(ends[0])
			lines.surface_add_vertex(ends[1])
	lines.surface_end()
	%PoseGrid.mesh = lines
