extends Node
## Moves Ms Water's ears the way a cat's move.
##
## Each ear is a rigid part that turns about a pivot at its base. An ear pose is
## Vector3(back, out, swivel) in degrees:
## - back tilts the tip toward the back of the head (negative leans it forward),
## - out swings the tip away from the head's centre line,
## - swivel turns the ear's opening outward and round toward the back.
## Back and swivel turn the ear about the middle of its base. Out hinges it at the inner corner of
## its base, the corner nearest the top of her head, which stays planted: a cat's ear folds down
## sideways from there. Hinged at the middle, that corner would lift clear of her head.
## Set `left` and `right` directly (they animate well), or use the helpers.

const POSES: Dictionary[StringName, Vector3] = {
	&"neutral": Vector3.ZERO,
	&"alert": Vector3(-10.0, -5.0, -10.0),
	# Out to the sides like wings. The ears face half outward at rest, so leaning
	# them forward while folding them out is what sends the tips straight sideways.
	&"airplane": Vector3(-35.0, 30.0, 0.0),
	# Half-way out to the sides: dejected or tired.
	&"droop": Vector3(-18.0, 17.0, 0.0),
	# Laid flat along the head, openings turned down and back.
	&"back": Vector3(75.0, 6.0, 110.0),
}
## One ear turned toward a sound at the side.
const LISTEN: Vector3 = Vector3(4.0, 6.0, 40.0)
## How far a twitch flicks the ear from wherever it is.
const TWITCH: Vector3 = Vector3(10.0, 10.0, 12.0)

## Pivot of her left ear (model +X) and her right ear (model -X). Each pivot's
## local axes are X across the ear, Y up it and Z the way it faces.
@export var left_pivot: Node3D
@export var right_pivot: Node3D

@export var left: Vector3 = Vector3.ZERO:
	set(value):
		left = value
		_apply()

@export var right: Vector3 = Vector3.ZERO:
	set(value):
		right = value
		_apply()

var _left_rest: Transform3D
var _right_rest: Transform3D
## Half the width of an ear's base, measured from the ear as built.
var _half_base: float = 0.0
var _rest_known: bool = false


func articulated() -> bool:
	return left_pivot != null and right_pivot != null


func _ready() -> void:
	if not articulated(): return
	_left_rest = left_pivot.transform
	_right_rest = right_pivot.transform
	for part: Node in left_pivot.get_children():
		if part is MeshInstance3D and not String(part.name).contains("Fluff") and not String(part.name).ends_with("Outline"):
			_half_base = (part as MeshInstance3D).get_aabb().size.x * 0.5
	_rest_known = true
	_apply()


## Eases both ears to a named pose. Await the returned tween's `finished` to wait for it.
func move_to(pose_name: StringName, seconds: float = 0.22) -> Tween:
	assert(POSES.has(pose_name), "unknown ear pose: " + pose_name)
	var pose: Vector3 = POSES[pose_name]
	var tween: Tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, ^"left", pose, seconds)
	tween.tween_property(self, ^"right", pose, seconds)
	return tween


## Flicks one ear twice, quickly, and returns it to where it was.
func twitch(left_ear: bool) -> Tween:
	var property: NodePath = ^"left" if left_ear else ^"right"
	var home: Vector3 = left if left_ear else right
	var tween: Tween = create_tween()
	tween.tween_property(self, property, home + TWITCH, 0.05)
	tween.tween_property(self, property, home, 0.07)
	tween.tween_property(self, property, home + TWITCH * 0.6, 0.04)
	tween.tween_property(self, property, home, 0.09)
	return tween


func _apply() -> void:
	if not _rest_known:
		return
	left_pivot.transform = _left_rest * _pose_transform(left, 1.0)
	right_pivot.transform = _right_rest * _pose_transform(right, -1.0)


## The pivots' X axes both point toward model +X, so the mirrored ear turns the
## opposite way about its Y and Z axes; `side` is 1 for the left ear, -1 for the right.
func _pose_transform(pose: Vector3, side: float) -> Transform3D:
	var back: Basis = Basis(Vector3.RIGHT, deg_to_rad(-pose.x))
	var out: Basis = Basis(Vector3.BACK, deg_to_rad(-side * pose.y))
	var swivel: Basis = Basis(Vector3.UP, deg_to_rad(side * pose.z))
	# The inner corner of the base is toward the middle of her head: -X for her left ear, +X for her right.
	var corner: Vector3 = Vector3(-side * _half_base, 0.0, 0.0)
	return Transform3D(out, corner - out * corner) * Transform3D(back * swivel, Vector3.ZERO)
