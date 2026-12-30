extends "board_item.gd"
## A person from the pose editor, on the board as OpenPose draws it. It is moved, resized
## and turned like any object; its pose is changed in the editor.

const BoardPose = preload("board_pose.gd")
const PoseBody = preload("pose_body.gd")
const PoseFigure = preload("pose_figure.gd")

const LIMB_STRENGTH: float = 0.6
## Half the width of a limb, in metres of the person.
const THICKNESS: float = 0.021
const RIM: Color = Color("101018")
## In halves of a limb.
const RIM_WIDTH: float = 3.6

## What the editor needs to go on with it: the body, and yaw, pitch, distance and target.
var body: PoseBody = null
var view: Array = []
## The 18 joints as the camera saw them, in metres from the hips.
var flat: PackedVector2Array = []:
	set(value):
		flat = value
		queue_redraw()
## Joints one does not see; OpenPose leaves them out with their limbs.
var unseen: Array[int] = []:
	set(value):
		unseen = value
		queue_redraw()
## Where the hips are on the layer, and how large and how much turned the person is there.
var at: Vector2 = Vector2.ZERO:
	set(value):
		at = value
		queue_redraw()
var metre: float = 100.0:
	set(value):
		metre = value
		limb = value * THICKNESS
var tilt: float = 0.0
## A dark rim, to be seen in front of a scene. The picture generator gets it without.
var has_rim: bool = true
## Half the width of a limb on the layer.
var limb: float = 1.0:
	set(value):
		limb = value
		queue_redraw()


func kind() -> String:
	return "person"


## On the layer. `angle` is not used: turning moves the joints themselves.
func joints() -> PackedVector2Array:
	return Transform2D(tilt, Vector2.ONE * metre, 0.0, at) * flat


func upright_box() -> Rect2:
	var places := joints()
	if places.is_empty():
		return Rect2()
	var box := Rect2(places[0], Vector2.ZERO)
	for place: Vector2 in places:
		box = box.expand(place)
	return box.grow(limb)


func is_at(place: Vector2, reach: float) -> bool:
	return _is_limb_at(place, place, reach)


func is_touched_by(from: Vector2, to: Vector2, radius: float) -> bool:
	return _is_limb_at(from, to, radius)


func copy(change: Transform2D, alpha: float) -> BoardItem:
	var other := BoardPose.new()
	other.body = body
	other.view = view
	other.flat = flat
	other.unseen = unseen
	other.at = change * at
	other.metre = metre * change.get_scale().x
	other.tilt = tilt + change.get_rotation()
	other.color = Color(color, color.a * alpha)
	return other


func _is_limb_at(from: Vector2, to: Vector2, reach: float) -> bool:
	var places := joints()
	for one: Vector2i in PoseFigure.LIMBS:
		if one.x not in unseen and one.y not in unseen:
			var nearest := Geometry2D.get_closest_points_between_segments(places[one.x], places[one.y], from, to)
			if nearest[0].distance_to(nearest[1]) < reach + limb:
				return true
	return false


## Its colours have a meaning, so the chosen colour only makes it more or less strong.
func _update_look() -> void:
	super()
	modulate = Color.WHITE


## As in controlnet_aux, open_pose/util.py: limbs first and darker, then the joints.
func _draw() -> void:
	var places := joints()
	for one: Vector2i in PoseFigure.LIMBS if has_rim and not places.is_empty() else []:
		if one.x not in unseen and one.y not in unseen:
			draw_line(places[one.x], places[one.y], RIM, limb * RIM_WIDTH)
	for i: int in places.size() if has_rim else 0:
		if i not in unseen:
			draw_circle(places[i], limb * RIM_WIDTH * 0.5, RIM)
	for i: int in PoseFigure.LIMBS.size() if not places.is_empty() else 0:
		var from := places[PoseFigure.LIMBS[i].x]
		var to := places[PoseFigure.LIMBS[i].y]
		if PoseFigure.LIMBS[i].x in unseen or PoseFigure.LIMBS[i].y in unseen or from.distance_to(to) < limb * 0.01:
			continue
		draw_set_transform((from + to) * 0.5, (to - from).angle(), Vector2(from.distance_to(to) * 0.5, limb))
		draw_circle(Vector2.ZERO, 1.0, Color(PoseFigure.COLORS[i] * LIMB_STRENGTH, 1.0))
	for i: int in places.size():
		if i not in unseen:
			draw_set_transform(places[i], 0.0, Vector2.ONE * limb)
			draw_circle(Vector2.ZERO, 1.0, PoseFigure.COLORS[i])
