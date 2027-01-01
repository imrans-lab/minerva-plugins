extends RefCounted
## A run of bones solved as a string of points, used for her tail and her clothes.
##
## Each step the points move toward a desired pose (all at once, or trailing behind
## it), keep their bone lengths, are pushed out of forbidden space, and may be
## pulled so the tip reaches a target. Then each bone is aimed along its solved
## segment. Everything is in the skeleton's own space.

var skeleton: Skeleton3D
var bones: PackedInt32Array
## How much of the way to the desired pose the points move each step: 1 sits on it, less trails behind.
var follow: float = 1.0
## Fraction of a point's speed lost each step; lower lets cloth swing on past its rest.
var drag: float = 1.0
## Cloth hangs: its desired pose keeps the bones' rest directions in space, turning only with
## its parent bone's turn about the vertical, however else that bone is tilted.
var hangs: bool = false
## A hanging chain turns about the vertical with its parent bone. It can also take a share of the
## further turn of another bone (the skirt hangs from her hips but is tied at her waist), which
## carries it round the vertical through its parent bone.
var turn_bone: int = -1
var turn_share: float = 1.0
## Tilts a hanging chain outward from the vertical through flare_centre: 0 hangs as built, 1 is 45 degrees further out.
var flare: float = 0.0
var flare_centre: Vector3 = Vector3.ZERO
## The most, in radians, a bone may swing away from where it wants to point; stops cloth folding through itself.
var max_swing: float = PI
## Times the solve is repeated each step; a chain that reaches for a target needs more.
var passes: int = 3
## Called as keep_out.call(point, joint_index) -> point; moves a point out of forbidden space.
var keep_out: Callable = Callable()
## The callback's geometry stays fixed across one body's substeps. False for rules that read other chains.
var contacts_fixed: bool = false
var reach_target: Vector3 = Vector3.ZERO
## 0 ignores the target, 1 puts the tip on it if it can be reached; between, the tip is that far from its own pose to the target.
var reach_weight: float = 0.0

var _points: PackedVector3Array = []
var _previous: PackedVector3Array = []
var _lengths: PackedFloat32Array = []
var _rest_global: Array[Basis] = []
var _turn_rests: Dictionary[int, Basis] = {}
var _aims: PackedVector3Array = []
var _desired: Array[Basis] = []
var _started: bool = false
var _parent: int
var _rest_local: Array[Transform3D] = []
var _wanted: PackedVector3Array = []
var _contacts: Array[Contacts] = []


class Contacts:
	var points: Dictionary[Vector3, Vector3] = {}


## Repeated constraint passes often ask about exactly the same point. Cache only exact inputs, never rounded
## coordinates; cap storage even if a caller advances many substeps at once. Eviction changes work, not the result.
func _contact(point: Vector3, joint: int) -> Vector3:
	var cached: Dictionary[Vector3, Vector3] = _contacts[joint].points
	if cached.has(point):
		return cached[point]
	var moved: Vector3 = keep_out.call(point, joint)
	if cached.size() >= 64:
		cached.clear()
	cached[point] = moved
	return moved


func _init(p_skeleton: Skeleton3D, p_bones: PackedInt32Array) -> void:
	skeleton = p_skeleton
	bones = p_bones
	_parent = skeleton.get_bone_parent(bones[0])
	for i: int in bones.size():
		_rest_local.append(skeleton.get_bone_rest(bones[i]))
		_rest_global.append(skeleton.get_bone_global_rest(bones[i]).basis.orthonormalized())
		var next_origin: Vector3
		if i + 1 < bones.size():
			next_origin = skeleton.get_bone_global_rest(bones[i + 1]).origin
			_lengths.append(skeleton.get_bone_global_rest(bones[i]).origin.distance_to(next_origin))
		else:
			_lengths.append(_lengths[-1] if i > 0 else 0.3)  # the last bone is as long as the one before it
	_points.resize(bones.size() + 1)
	_previous.resize(bones.size() + 1)
	_desired.resize(bones.size())
	_aims.resize(bones.size())
	_wanted.resize(_points.size())
	for joint: int in _points.size():
		_contacts.append(Contacts.new())


## The last bone has no bone after it to measure its length by; this says how long it really is.
func set_end_length(length: float) -> void:
	_lengths[_lengths.size() - 1] = length


## Where the chain starts and ends as last solved, for anything that has to stay clear of it.
func root() -> Vector3:
	return _points[0]


func tip() -> Vector3:
	return _points[_points.size() - 1]


## How far a bone has turned about the vertical from its rest pose.
func _yaw_of(bone: int) -> Quaternion:
	if not _turn_rests.has(bone):
		_turn_rests[bone] = skeleton.get_bone_global_rest(bone).basis.orthonormalized()
	var turned: Quaternion = (skeleton.get_bone_global_pose(bone).basis.orthonormalized() * _turn_rests[bone].inverse()).get_rotation_quaternion()
	if absf(turned.w) + absf(turned.y) < 1e-4:
		return Quaternion.IDENTITY
	return Quaternion(0.0, turned.y, 0.0, turned.w).normalized()


## Advances the chain one step and poses the bones. `pose` is a local rotation per bone; a chain
## that hangs ignores it. `settle` jumps the chain to rest on its desired pose.
func step(pose: Array[Quaternion] = [], settle: bool = false, reuse_contacts: bool = false, steps: int = 1) -> void:
	if not reuse_contacts or not contacts_fixed or settle:
		for contact: Contacts in _contacts:
			contact.points.clear()
	var parent: Transform3D = skeleton.get_bone_global_pose(_parent)
	if hangs:
		# The root joint rides its parent bone; every joint after it hangs from the one before.
		var parent_yaw: Quaternion = _yaw_of(_parent)
		var further: Quaternion = Quaternion.IDENTITY
		_wanted[0] = parent * _rest_local[0].origin
		if turn_bone >= 0:
			further = Quaternion.IDENTITY.slerp(parent_yaw.inverse() * _yaw_of(turn_bone), turn_share)
			_wanted[0] = parent.origin + further * (_wanted[0] - parent.origin)
		var yaw: Basis = Basis(parent_yaw * further)
		for i: int in bones.size():
			_desired[i] = yaw * _rest_global[i]
			_aims[i] = _desired[i].y
			var outward: Vector3 = (_wanted[i] - flare_centre) * Vector3(1.0, 0.0, 1.0)
			if flare > 0.0 and outward.length() > 1e-3:
				_aims[i] = (_aims[i] + outward.normalized() * flare).normalized()
			_wanted[i + 1] = _wanted[i] + _aims[i] * _lengths[i]
	else:
		var frame: Transform3D = parent
		for i: int in bones.size():
			frame = frame * Transform3D(Basis(pose[i]), _rest_local[i].origin)
			_desired[i] = frame.basis.orthonormalized()
			_aims[i] = _desired[i].y
			_wanted[i] = frame.origin
		_wanted[bones.size()] = _wanted[bones.size() - 1] + _aims[bones.size() - 1] * _lengths[bones.size() - 1]

	if settle or not _started:
		_points = _wanted.duplicate()
		_previous = _wanted.duplicate()
		_started = true
	_points[0] = _wanted[0]
	_previous[0] = _wanted[0]
	var drag_retained: float = 1.0 - drag if steps == 1 else pow(1.0 - drag, steps)
	for i: int in range(1, _points.size()):
		var moved: Vector3 = (_points[i] - _previous[i]) * drag_retained
		_previous[i] = _points[i]
		# Hanging cloth catches up last at its far end; a posed chain follows evenly along its length.
		var blend: float = follow / float(i) if hangs else follow
		if steps > 1:
			blend = 1.0 - pow(1.0 - blend, steps)
		_points[i] = (_points[i] + moved).lerp(_wanted[i], blend)

	var last: int = _points.size() - 1
	var tip_goal: Vector3 = _wanted[last].lerp(reach_target, reach_weight)
	for _pass: int in passes:
		if reach_weight > 0.0:
			# Put the tip on its goal and drag the rest of the chain after it.
			_points[last] = tip_goal
			for i: int in range(last - 1, 0, -1):
				_points[i] = _points[i + 1] + (_points[i] - _points[i + 1]).normalized() * _lengths[i]
		for i: int in range(1, _points.size()):
			var along: Vector3 = _points[i] - _points[i - 1]
			var direction: Vector3 = along.normalized() if along.length() > 1e-5 else _aims[i - 1]
			var swung: float = _aims[i - 1].angle_to(direction)
			if swung > max_swing:
				direction = _aims[i - 1].slerp(direction, max_swing / swung)
			_points[i] = _points[i - 1] + direction * _lengths[i - 1]
			if keep_out.is_valid():
				_points[i] = _contact(_points[i], i)

	var above: Basis = parent.basis.orthonormalized()
	for i: int in bones.size():
		# A link whose two ends have been pushed to the same place has no direction of its own.
		var link: Vector3 = _points[i + 1] - _points[i]
		var solved: Vector3 = link.normalized() if link.length() > 1e-5 else _aims[i]
		# Cloth is turned from where it hangs. A posed chain is turned from where the bone above
		# carries it, so its roll runs smoothly down its length however far it is bent from its pose.
		var start: Basis = _desired[i] if hangs else (above * _rest_local[i].basis).orthonormalized()
		if start.y.is_zero_approx() or solved.is_zero_approx():
			# Seen once or twice as the scene starts, cause not yet found: leave the bone as it is and say so.
			push_warning("chain: nothing to aim %s by (from %s to %s)" % [skeleton.get_bone_name(bones[i]), start.y, solved])
			above = above * Basis(skeleton.get_bone_pose_rotation(bones[i]))
			continue
		var aimed: Basis = Basis(Quaternion(start.y, solved)) * start
		skeleton.set_bone_pose_rotation(bones[i], (above.inverse() * aimed).get_rotation_quaternion())
		above = aimed
