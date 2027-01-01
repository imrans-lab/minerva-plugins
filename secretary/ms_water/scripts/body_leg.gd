extends RefCounted

const BodySide = preload("body_side.gd").BodySide
const MsWaterBones = preload("ms_water_bones.gd")
## One leg and its foot, written once and made for each side.
##
## A leg has no dials of its own: the body places her hips and each leg is then bent so that its
## foot stays where it stands, or knelt so that her shin lies along the floor for all fours.

const Turn := MsWaterBones.Turn
const FRONT: Vector3 = MsWaterBones.FRONT

## How far her knees turn outward at a full crouch, and her toes point down in the air.
const KNEE_OUT_DEGREES: float = 28.0
const TOE_POINT_DEGREES: float = 38.0
## In her heels, how far each paw tips forward. The heel mesh uses this pitch, and its height is MsWaterBody.HEEL_RISE does.
const HEEL_PITCH_DEGREES: float = 12.0
## On all fours (see MsWaterBody.ALL_FOURS_PITCH_DEGREES): how high off the floor her ankles are.
const ALL_FOURS_ANKLE_UP: float = 0.24

var side: BodySide

var _bones: MsWaterBones
var _skeleton: Skeleton3D
var _upper: int
var _lower: int
var _foot: int
## The lengths of her thigh and shin, as built.
var _thigh: float
var _shin: float


func _init(p_side: BodySide, bones: MsWaterBones, thigh: float, shin: float) -> void:
	side = p_side
	_bones = bones
	_skeleton = bones.skeleton
	_upper = bones.find(side.bone("UpperLeg"))
	_lower = bones.find(side.bone("LowerLeg"))
	_foot = bones.find(side.bone("Foot"))
	_thigh = thigh
	_shin = shin


## Stands the leg under her hips, which the body has just placed: `apart` is how far out to its own
## side the foot stands, `shift` how far her hips have moved across, and `drop` how far they have
## come down. `crouch` turns the knee outward, `hop` (how far through a hop she is) points her
## toes down in the air, and `heels` tips the foot forward for her shoes.
func stand(apart: float, shift: float, drop: float, crouch: float, hop: float, heels: float) -> void:
	var toes: float = TOE_POINT_DEGREES * clampf(hop * 3.0, 0.0, 1.0)
	# The leg leans toward its own foot: out to its side for her stance, and back the other way as her hips move across.
	var sideways: float = side.mirror * apart - shift
	var across: float = rad_to_deg(atan2(sideways, _thigh + _shin - drop))
	# Its knee bends by just enough that the foot stays where it is: the two leg bones and the
	# hip-to-ankle line make a triangle.
	var reach: float = sqrt((_thigh + _shin - drop) * (_thigh + _shin - drop) + sideways * sideways)
	var at_hip: float = rad_to_deg(acos(clampf((_thigh * _thigh + reach * reach - _shin * _shin) / (2.0 * _thigh * reach), -1.0, 1.0)))
	var at_knee: float = 180.0 - rad_to_deg(acos(clampf((_thigh * _thigh + _shin * _shin - reach * reach) / (2.0 * _thigh * _shin), -1.0, 1.0)))
	_bones.turn(_upper, [Turn.new(FRONT, across), Turn.new(Vector3.UP, side.mirror * KNEE_OUT_DEGREES * crouch), Turn.new(Vector3.RIGHT, -at_hip)])
	_bones.turn(_lower, [Turn.new(Vector3.RIGHT, at_knee)])
	_bones.turn(_foot, [Turn.new(Vector3.RIGHT, at_hip - at_knee + toes + heels * HEEL_PITCH_DEGREES), Turn.new(FRONT, -across)])


## Where the ankle is now, in the skeleton's space.
func ankle() -> Vector3:
	return _skeleton.get_bone_global_pose(_foot).origin


## Bends the leg knee-first to put the ankle at `ankle_at`, and turns the paw to
## `facing` (a turn about the upright), its toes pointed down by `toes` degrees, and tipped forward
## for her heels. `weight` blends from the pose the leg already has.
func walk_to(ankle_at: Vector3, facing: Basis, toes: float, heels: float, weight: float) -> void:
	if weight <= 0.0:
		return
	_bones.reach(_upper, _lower, _foot, 0.0, ankle_at, facing * FRONT, weight)
	var lower: Basis = _skeleton.get_bone_global_pose(_lower).basis.orthonormalized()
	var paw: Basis = facing * Basis(Vector3.RIGHT, deg_to_rad(toes + heels * HEEL_PITCH_DEGREES)) * _skeleton.get_bone_global_rest(_foot).basis.orthonormalized()
	_skeleton.set_bone_pose_rotation(_foot, _skeleton.get_bone_pose_rotation(_foot).slerp((lower.inverse() * paw).get_rotation_quaternion(), weight))


## In a chair the thigh slopes slightly down and forward from the hip, the shin hangs down
## and the foot stays level. Use the same ankle reach and foot orientation as on a walk.
func sit(facing: Basis, weight: float) -> void:
	var hip: Vector3 = _skeleton.get_bone_global_pose(_upper).origin
	var thigh_direction: Vector3 = (FRONT + Vector3.DOWN * _bones.layout.seated_thigh_slope).normalized()
	var ankle_at: Vector3 = hip + facing * (thigh_direction * _thigh + Vector3.DOWN * _shin)
	walk_to(ankle_at, facing, 0.0, 0.0, weight)


## On all fours she kneels: the leg is bent so that her knee comes down in front of her ankle, which
## lies behind her hips just off the floor, the top of her foot to the floor and her toes pointing
## back. `spun` is how far round her whole body has turned, `apart` how far out to its side the
## foot is, and `weight` blends from the pose the leg already has.
func kneel(spun: Basis, apart: float, weight: float) -> void:
	var hip: Vector3 = _skeleton.get_bone_global_pose(_upper).origin
	var ankle_at: Vector3 = Vector3(hip.x, _bones.layout.ground_y + ALL_FOURS_ANKLE_UP + _bones.layout.all_fours_toe_lift * sin(PI * sqrt(weight)), hip.z) + spun * Vector3(side.mirror * apart, 0.0, -_bones.layout.all_fours_ankle_back)
	_bones.reach(_upper, _lower, _foot, 0.0, ankle_at, spun * Vector3(side.mirror * 0.1, -1.0, 0.6), weight)
	var lower: Basis = _skeleton.get_bone_global_pose(_lower).basis.orthonormalized()
	var laid_back: Basis = spun * Basis(Vector3.RIGHT, PI * 0.94) * _skeleton.get_bone_global_rest(_foot).basis.orthonormalized()
	_skeleton.set_bone_pose_rotation(_foot, _skeleton.get_bone_pose_rotation(_foot).slerp((lower.inverse() * laid_back).get_rotation_quaternion(), smoothstep(0.35, 1.0, weight) if _bones.layout.all_fours_toe_lift > 0.0 else weight))


## The knee tracks outward around the ribs on the way into the squat. Each segment
## turns from its own built direction, including the small rest bend at the knee.
func place(frame: Transform3D, foot: Vector3, toes: float, spread: float) -> void:
	var hip: Vector3 = _skeleton.get_bone_global_pose(_upper).origin
	var target: Vector3 = frame * foot
	var toward: Vector3 = (target - hip).normalized()
	var length: float = hip.distance_to(target)
	var along: float = (_thigh * _thigh + length * length - _shin * _shin) / (2.0 * length)
	var bend: Vector3 = frame.basis * Vector3(side.mirror * spread * 0.75, 0.0, 1.0)
	var knee: Vector3 = hip + toward * along + bend.slide(toward).normalized() * sqrt(maxf(0.0, _thigh * _thigh - along * along))
	_aim(_upper, _lower, knee - hip)
	_aim(_lower, _foot, target - knee)
	var foot_basis: Basis = frame.basis * Basis(Vector3.RIGHT, deg_to_rad(toes))
	_bones.blend_to_swing(_foot, (_bones.moved(_lower).basis.inverse() * foot_basis).orthonormalized().get_rotation_quaternion(), 1.0)


func _aim(joint: int, tip: int, direction: Vector3) -> void:
	var rest: Vector3 = _bones.rest_origin(tip) - _bones.rest_origin(joint)
	var parent: Basis = _bones.moved(_skeleton.get_bone_parent(joint)).basis
	var swing: Quaternion = Quaternion(rest.normalized(), (parent.inverse() * direction).normalized())
	_bones.blend_to_swing(joint, swing, 1.0)
