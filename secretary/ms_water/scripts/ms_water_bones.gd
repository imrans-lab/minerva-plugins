extends RefCounted

const MsWaterBodyLayout = preload("ms_water_body_layout.gd")
## What everything that poses a skeleton shares: finding a bone, turning it from its rest pose about
## model-space axes, bending a limb of two bones to reach a point, and measuring bones as they lie
## at rest and how far they have moved from it.

const FRONT: Vector3 = Vector3(0.0, 0.0, 1.0)


## One turn about an axis in model space as it lies in the rest pose, in degrees.
class Turn:
	var axis: Vector3
	var degrees: float

	func _init(p_axis: Vector3, p_degrees: float) -> void:
		axis = p_axis
		degrees = p_degrees


var skeleton: Skeleton3D
var layout: MsWaterBodyLayout

## For each bone asked about so far, the inverse of its rest pose in the skeleton's space.
var _rests_inverse: Dictionary[int, Transform3D] = {}


func _init(p_skeleton: Skeleton3D, p_layout: MsWaterBodyLayout) -> void:
	skeleton = p_skeleton
	layout = p_layout


## The index of a bone that has to be there.
func find(bone: String) -> int:
	var index: int = skeleton.find_bone(bone)
	assert(index >= 0, "the skeleton has no bone called " + bone)
	return index


func head_centre_at_rest() -> Vector3:
	return Vector3(0.0, layout.head_lift, 0.0)


func rest_origin(bone: int) -> Vector3:
	return skeleton.get_bone_global_rest(bone).origin


## How far a bone's head is from the next bone's head, as built.
func length_between(bone: int, next: int) -> float:
	return rest_origin(bone).distance_to(rest_origin(next))


## Where a bone is now compared with its rest pose: what carries a point built beside the bone to
## where the bone has taken it.
func moved(bone: int) -> Transform3D:
	if not _rests_inverse.has(bone):
		_rests_inverse[bone] = skeleton.get_bone_global_rest(bone).affine_inverse()
	return skeleton.get_bone_global_pose(bone) * _rests_inverse[bone]


## Turns a bone from its rest pose about model-space axes, first turn outermost.
func turn(bone: int, turns: Array[Turn]) -> void:
	var to_bone: Basis = skeleton.get_bone_global_rest(bone).basis.inverse()
	var rotation: Quaternion = skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
	for item: Turn in turns:
		rotation *= Quaternion((to_bone * item.axis).normalized(), deg_to_rad(item.degrees))
	skeleton.set_bone_pose_rotation(bone, rotation)


## The turn a list of turns makes, about model-space axes, first turn outermost: what `turn` does
## to a bone, seen from outside it.
static func turned(turns: Array[Turn]) -> Basis:
	var rotation: Quaternion = Quaternion.IDENTITY
	for item: Turn in turns:
		rotation *= Quaternion(item.axis.normalized(), deg_to_rad(item.degrees))
	return Basis(rotation)


## Turns a bone part of the way from its present pose back to its rest pose.
func ease_to_rest(bone: int, weight: float) -> void:
	skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp(skeleton.get_bone_rest(bone).basis.get_rotation_quaternion(), weight))


## Bends a limb of two bones (arm or leg) so that its end, or a point `past_end` beyond it along the
## lower bone, is at `target`. The limb is a triangle: its root, its middle joint and the target; the
## middle joint goes toward `bend_way`. Each bone is swung, without rolling, from the way it lies
## hanging to the way it has to point. `weight` blends from the pose the limb already has. `hang` is
## the turn (about model-space axes) from how the limb is built to how it hangs, for a limb that is
## not built hanging: which way a bone's sides face after a swing depends on where the swing starts,
## so an arm built level starts from where it hangs, and its paw arrives turned as it always did.
func reach(upper: int, lower: int, end: int, past_end: float, target: Vector3, bend_way: Vector3, weight: float, hang: Quaternion = Quaternion.IDENTITY) -> void:
	var root: Vector3 = skeleton.get_bone_global_pose(upper).origin
	var upper_length: float = length_between(upper, lower)
	var lower_length: float = length_between(lower, end) + past_end
	var span: float = clampf(root.distance_to(target), absf(upper_length - lower_length) + 0.01, upper_length + lower_length - 0.01)
	var toward: Vector3 = (target - root).normalized()
	bend_way = (bend_way - toward * bend_way.dot(toward)).normalized()
	var at_root: float = acos(clampf((upper_length * upper_length + span * span - lower_length * lower_length) / (2.0 * upper_length * span), -1.0, 1.0))
	var middle: Vector3 = root + (toward * cos(at_root) + bend_way * sin(at_root)) * upper_length
	# The directions are taken back to how the bone above lay at rest, which is the frame `turn` works in.
	var at_rest: Vector3 = hang * (rest_origin(end) - rest_origin(upper)).normalized()
	var above: int = skeleton.get_bone_parent(upper)
	var above_turned: Basis = (skeleton.get_bone_global_pose(above).basis * skeleton.get_bone_global_rest(above).basis.inverse()).orthonormalized()
	var upper_swing: Quaternion = Quaternion(at_rest, (above_turned.inverse() * (middle - root)).normalized())
	var lower_swing: Quaternion = Quaternion(at_rest, ((above_turned * Basis(upper_swing)).inverse() * (root + toward * span - middle)).normalized())
	# From the pose as built: the upper bone is first turned to hang and then swung; the lower bone's swing,
	# worked out against the hanging limb, is the same turn seen from the limb as built.
	blend_to_swing(upper, upper_swing * hang, weight)
	blend_to_swing(lower, hang.inverse() * lower_swing * hang, weight)


## Turns a bone part of the way from its present pose to its rest pose swung by `swing` (a turn about model-space axes).
func blend_to_swing(bone: int, swing: Quaternion, weight: float) -> void:
	var to_bone: Quaternion = skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion().inverse()
	var swung: Quaternion = skeleton.get_bone_rest(bone).basis.get_rotation_quaternion() * (to_bone * swing * to_bone.inverse())
	skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp(swung, weight))
