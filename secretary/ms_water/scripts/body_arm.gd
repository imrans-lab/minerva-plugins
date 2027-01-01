extends RefCounted

const BodyArmPosture = preload("body_arm_posture.gd")
const BodySide = preload("body_side.gd").BodySide
const MsWaterBones = preload("ms_water_bones.gd")
## One arm and its hand, written once and made for each side.
##
## Its dials hold until changed and the body poses the arm from them: the arm is turned about
## model-space axes as they lie in the rest pose, mirrored for her right, so the same numbers suit
## both arms. Its paw can also be set down on the floor (for all fours) or sent to a place on her
## face, which bends the whole arm to put it there; and it can hold a rod (her pointer, MsWaterPointer):
## a hold says where the rod is to be, and the arm and wrist are bent to put her paw round it there.

const FaceLayout := preload("../assets/face_layout.gd")
const Turn := MsWaterBones.Turn
const FRONT: Vector3 = MsWaterBones.FRONT

## Her arm's dials at 1 (and -1). Raised out to her side from hanging (0.6 is level): it goes no
## higher, 40 degrees above level, because her head is big and her arm short: much higher and her
## arm, beside her head, passes into it (it would need about 30 more to clear the top of her head).
## Swung round to her front past straight ahead, or straight back; the elbow bent. Each but the raise
## is about a fifth beyond a limber person ("human++": she is a cat).
const RAISE_DEGREES: float = 100.0
const FORWARD_DEGREES: float = 125.0
const BACK_DEGREES: float = 80.0
const BEND_DEGREES: float = 155.0
## How far a walking swing of 1 carries the arm forward from the shoulder.
const SWING_DEGREES: float = 60.0
## How far the upper arm rolls about its own length for an arm twist of 1; this aims where the elbow folds.
const TWIST_DEGREES: float = 110.0
## Wrist: roll about the forearm; bend toward the palm or the back of the paw (the same each way, so a
## move from one to the other is as smooth as any); and bend sideways in the plane of the palm, toward
## the thumb or toward the little finger, which is how a stick is aimed up or down.
const HAND_TWIST_DEGREES: float = 110.0
const HAND_BEND_DEGREES: float = 90.0
const HAND_TOWARD_THUMB_DEGREES: float = 30.0
const HAND_TOWARD_LITTLE_DEGREES: float = 40.0
## Finger curl at each knuckle: relaxed (curl 0) and in a fist (curl 1). Curl -1 is straight.
const FINGER_RELAXED_DEGREES: float = 18.0
const FINGER_FIST_DEGREES: float = 85.0
const FINGER_NAMES: PackedStringArray = ["Index", "Middle", "Ring", "Little"]
## How far her fingers and thumb curl in her idle posture.
const IDLE_FINGERS: float = 0.35
## A paw sent to her face: how far its palm stands off the surface.
const PAW_OFF_FACE: float = 0.13
## On all fours, where the paw is set down, measured from under its shoulder (to her side, and forward).
const ALL_FOURS_PAW: Vector2 = Vector2(0.06, 0.15)
## Her fingers and thumb as a hold opens (grip 0: open to take or let go) and closes round a rod (grip 1):
## closed, a fist, each finger wrapped over the rod's handle with its pad resting on it.
const HOLD_OPEN_FINGERS: float = -0.6
const HOLD_OPEN_THUMB: float = -0.8
const HOLD_CLOSED_FINGERS: float = 1.0
const HOLD_CLOSED_THUMB: float = 0.98
## Distance from the pointer's butt to the grip marked on the rig.
const BUTT_OUT: float = 0.3
## A hold's sums are refined this many times: a wrist turn beyond its range is cut back to it, which
## moves the paw, and the arm is bent again for where the paw now is (keeping the anchor in place).
const HOLD_ROUNDS: int = 16


## Where a hold wants the rod: its frame (x along the rod from its butt end) in the skeleton's space,
## or in her own frame when `her` (MsWaterBody.on_floor's frame: it walks and turns with her); which
## way her elbow goes, in her own frame; and the point `anchor` along the rod from its butt end that is
## put exactly there (the tip when pointing, her grip when taking or laying it down) should her wrist
## not turn far enough to put the whole rod there.
class Hold:
	var rod: Transform3D
	var her: bool
	var elbow: Vector3
	var anchor: float

	## An aiming hold instead (see aiming()): the rod's tip at `tip` (in the space `her` says), her wrist
	## turned by the dials `wrist` (as `hand`) and her palm facing `palm` (her own frame) as nearly as it can.
	var aims: bool = false
	var tip: Vector3 = Vector3.ZERO
	var palm: Vector3 = Vector3.ZERO
	var wrist: Vector3 = Vector3.ZERO
	## Or the arm exactly as it is posed now (current_hold()): its bones' turns and its wrist dials.
	var posed: Array[Quaternion] = []
	## With `her`: in the frame of her chest as it is posed (as built, moved with her), not her own frame
	## on the floor: a hold in front of her then goes with her when she hops, crouches, leans or turns on the spot.
	var on_chest: bool = false

	func _init(p_rod: Transform3D, p_her: bool, p_elbow: Vector3, p_anchor: float) -> void:
		rod = p_rod
		her = p_her
		elbow = p_elbow
		anchor = p_anchor

	## A hold that aims the rod's tip: her wrist is set first, to `p_wrist`, and her arm then reaches
	## the tip to `p_tip` (skeleton space) as a limb whose end is the tip.
	static func aiming(p_tip: Vector3, p_palm: Vector3, p_elbow: Vector3, p_wrist: Vector3, p_length: float) -> Hold:
		var made: Hold = Hold.new(Transform3D.IDENTITY, false, p_elbow, p_length)
		made.aims = true
		made.tip = p_tip
		made.palm = p_palm
		made.wrist = p_wrist
		return made


var side: BodySide

## 0 hangs as in the reference drawing, 0.6 is about level (as built), 1 raised high; a little below 0 hangs closer to her.
var raise: float = 0.0
## 1 swings the arm round to her front; negative swings it straight back.
var forward: float = 0.0
## 0 is a straight elbow, 1 bent so the forearm comes forward.
var bend: float = 0.0
## 1 rolls the upper arm so the elbow folds the forearm inward and up (toward her head); -1 so it folds behind her.
var twist: float = 0.0
## Wrist: x rolls the hand about the forearm, y bends it toward the palm (negative: toward the back of the
## hand), z bends it sideways toward the thumb (negative: toward the little finger).
var hand: Vector3 = Vector3.ZERO
## Fingers, index to little as x, y, z, w: -1 straight, 0 relaxed, 1 curled into a fist.
var fingers: Vector4 = Vector4.ZERO
## Thumb: -1 held out away from the fingers, 0 relaxed, 1 folded across the palm.
var thumb: float = 0.0
## Laid over the dials while she walks: 1 swings the arm forward from the shoulder, -1 back (SWING_DEGREES).
var swing: float = 0.0
## A turn made before all the others, about model-space axes as they lie at rest: it undoes some of
## her back's bend, so the arm hangs as a relaxed arm hangs and not as her chest carries it: plumb
## across a sideways bend, and easing toward plumb in a deep bow (MsWaterBody.hung_arm sets it).
var unbent: Quaternion = Quaternion.IDENTITY
## The place on her face the paw has been sent to (one of FaceLayout.FACE_PLACES), or "" when it has
## not been sent anywhere; and how strongly it is held there: 0 leaves the arm to its dials, 1 holds the paw there.
var reach_place: String = ""
var reach_weight: float = 0.0
## How the arm hangs in her idle posture.
var idle: BodyArmPosture
## A hold (see hold()): how strongly it has the arm (0 leaves the arm to its dials and reaches, 1 is
## wholly the hold's), and where it wants the rod: eased from `hold_from` to `hold_to` as `hold_blend`
## runs 0 to 1 (each Hold's `anchor` eased with it). `rod_in_hand` is where the
## rod lies in her paw, in the paw's frame as built (see moved_hand()). `grip` closes her fingers: 0
## open, 1 round the rod.
var hold_weight: float = 0.0
var hold_from: Hold = null
var hold_to: Hold = null
var hold_blend: float = 1.0
var rod_in_hand: Transform3D = Transform3D.IDENTITY
var grip: float = 0.0
## The wrist dials the last hold worked out (x roll, y bend, z sideways, as `hand`).
var held_wrist: Vector3 = Vector3.ZERO

var _bones: MsWaterBones
var _skeleton: Skeleton3D
var _upper: int
var _lower: int
var _hand: int
var _head: int
var _chest: int
## The twist bones along the upper arm, nearest the shoulder first (see _pose_arm).
var _twists: PackedInt32Array = []
## Each finger's two bones, index to little, nearer the palm first; then the thumb's two.
var _finger_bones: PackedInt32Array = []
var _thumb_proximal: int
var _thumb_distal: int
## Her arm is built level: the turn about her front-to-back line that takes it from there to where it hangs.
var _hang_degrees: float
var _hang: Quaternion
## Directions read from the rest pose: along the whole arm (shoulder to wrist), along the forearm,
## out of the palm, the knuckle axis the fingers curl about, and the two axes the thumb folds and opens about.
var _along_arm: Vector3
var _along_forearm: Vector3
var _out_of_palm: Vector3
var _knuckle: Vector3
## Which way about the line out of her palm turns her paw toward her thumb (1 or -1, read from the rest pose).
var _toward_thumb: float
var _thumb_fold: Vector3
var _thumb_open: Vector3
var _reach_extended: bool = false


func _init(p_side: BodySide, bones: MsWaterBones, p_idle: BodyArmPosture) -> void:
	side = p_side
	idle = p_idle
	_bones = bones
	_skeleton = bones.skeleton
	_upper = bones.find(side.bone("UpperArm"))
	_lower = bones.find(side.bone("LowerArm"))
	_hand = bones.find(side.bone("Hand"))
	_head = bones.find("Head")
	_chest = bones.find("Chest")
	while _skeleton.find_bone("%sUpperArmTwist%d" % [side.name, _twists.size() + 1]) >= 0:
		_twists.append(_skeleton.find_bone("%sUpperArmTwist%d" % [side.name, _twists.size() + 1]))
	_hang_degrees = -side.mirror * _bones.layout.arm_built_raise_degrees
	_hang = Quaternion(FRONT, deg_to_rad(_hang_degrees))
	_along_arm = (bones.rest_origin(_hand) - bones.rest_origin(_upper)).normalized()
	_along_forearm = (bones.rest_origin(_hand) - bones.rest_origin(_lower)).normalized()
	if _skeleton.find_bone(side.bone("IndexProximal")) >= 0:
		_bind_fingers(bones)
	else:
		# A solid paw is built palm down, with its thumb side toward the front.
		_out_of_palm = Vector3.DOWN.slide(_along_forearm).normalized()
		_knuckle = _along_forearm.cross(_out_of_palm).normalized()
		_toward_thumb = signf(-_knuckle.dot(FRONT))


func _bind_fingers(bones: MsWaterBones) -> void:
	for finger: String in FINGER_NAMES:
		_finger_bones.append(bones.find(side.bone(finger + "Proximal")))
		_finger_bones.append(bones.find(side.bone(finger + "Distal")))
	_thumb_proximal = bones.find(side.bone("ThumbProximal"))
	_thumb_distal = bones.find(side.bone("ThumbDistal"))
	# Out of her palm: square to her forearm and to the line across her knuckles, on the side that faces down as built.
	var across_palm: Vector3 = bones.rest_origin(bones.find(side.bone("IndexProximal"))) - bones.rest_origin(bones.find(side.bone("LittleProximal")))
	_out_of_palm = _along_forearm.cross(across_palm).normalized()
	if _out_of_palm.dot(Vector3.DOWN) < 0.0:
		_out_of_palm = -_out_of_palm
	_knuckle = _along_forearm.cross(_out_of_palm).normalized()
	var thumb_side: Vector3 = bones.rest_origin(_thumb_proximal) - bones.rest_origin(_hand)
	_toward_thumb = signf(_out_of_palm.cross(_along_forearm).dot(thumb_side))
	var thumb_along: Vector3 = (bones.rest_origin(_thumb_distal) - bones.rest_origin(_thumb_proximal)).normalized()
	_thumb_fold = thumb_along.cross(_out_of_palm).normalized()
	_thumb_open = _along_forearm.cross(thumb_along).normalized()


## Poses the arm and hand from the dials, blended toward the idle posture by `idle_weight`.
func pose(idle_weight: float, offset: Vector4 = Vector4.ZERO) -> void:
	_pose_arm(lerpf(raise + offset.x, idle.raise, idle_weight), lerpf(forward + offset.y, idle.forward, idle_weight),
			lerpf(bend + offset.z, idle.bend, idle_weight), lerpf(twist + offset.w, idle.twist, idle_weight))
	_pose_hand(hand.lerp(Vector3.ZERO, idle_weight), fingers.lerp(Vector4.ONE * IDLE_FINGERS, idle_weight), lerpf(thumb, IDLE_FINGERS, idle_weight))


## Shifts the shoulder in model axes (out, up, forward) and lengthens the two arm segments.
## A zero reach restores the joint positions for the chair grip.
func extend_reach(shoulder_offset: Vector3, extension: Vector2) -> void:
	var extending: bool = extension != Vector2.ZERO or shoulder_offset != Vector3.ZERO
	if not extending and not _reach_extended: return
	_reach_extended = extending
	var parent: int = _skeleton.get_bone_parent(_upper)
	var mirrored_offset: Vector3 = Vector3(side.mirror * shoulder_offset.x, shoulder_offset.y, shoulder_offset.z)
	var local_offset: Vector3 = _skeleton.get_bone_global_rest(parent).basis.inverse() * mirrored_offset
	_skeleton.set_bone_pose_position(_upper, _skeleton.get_bone_rest(_upper).origin + local_offset)
	_skeleton.set_bone_pose_position(_lower, _skeleton.get_bone_rest(_lower).origin * (1.0 + extension.x))
	_skeleton.set_bone_pose_position(_hand, _skeleton.get_bone_rest(_hand).origin * (1.0 + extension.y))


## On all fours the paw is set down flat on the floor under its shoulder, fingers forward. `spun` is
## how far round her whole body has turned; `weight` blends from the pose the arm already has.
func plant(spun: Basis, weight: float) -> void:
	var shoulder_at: Vector3 = _skeleton.get_bone_global_pose(_upper).origin
	var wrist_at: Vector3 = Vector3(shoulder_at.x, _bones.layout.ground_y + _bones.layout.all_fours_wrist_up, shoulder_at.z) + spun * Vector3(side.mirror * ALL_FOURS_PAW.x, 0.0, ALL_FOURS_PAW.y)
	_bones.reach(_upper, _lower, _hand, 0.0, wrist_at, spun * Vector3(side.mirror * 0.4, 0.0, -1.0), weight, _hang)
	_untwist(weight)
	# The hand as built lies along her arm with its palm toward her; turn it to lie along the floor, palm down.
	var built: Basis = _skeleton.get_bone_global_rest(_hand).basis.orthonormalized()
	var floor_forward: Vector3 = spun * FRONT
	_lay_hand(floor_forward, Vector3.DOWN, built, weight)


## A supported or reaching open hand. Keep the fingers straight when the palm is planted.
func reach_open(wrist_target: Vector3, elbow_target: Vector3, along: Vector3, palm: Vector3) -> void:
	_pose_hand(Vector3.ZERO, -Vector4.ONE, -1.0)
	_bones.turn(_thumb_proximal, [Turn.new(_thumb_fold, -14.0)])
	_untwist(1.0)
	lay_paw(wrist_target, elbow_target, along, palm, 1.0)


## Put a solid paw over a rail, in skeleton space.
func lay_paw(wrist_target: Vector3, bend_direction: Vector3, fingers_along: Vector3, palm: Vector3, weight: float) -> void:
	_bones.reach(_upper, _lower, _hand, 0.0, wrist_target, bend_direction, weight, _hang)
	_lay_hand(fingers_along, palm.slide(fingers_along).normalized(),
			_skeleton.get_bone_global_rest(_hand).basis.orthonormalized(), weight)


func _lay_hand(along: Vector3, palm: Vector3, built: Basis, weight: float) -> void:
	var laid: Basis = Basis(along.cross(palm), along, palm) * Basis(_along_forearm.cross(_out_of_palm), _along_forearm, _out_of_palm).inverse() * built
	var fore: Basis = _skeleton.get_bone_global_pose(_lower).basis.orthonormalized()
	_skeleton.set_bone_pose_rotation(_hand, _skeleton.get_bone_pose_rotation(_hand).slerp((fore.inverse() * laid).get_rotation_quaternion(), weight))


## Bends the arm so its paw rests on the place on her face it has been sent to, if it has been sent
## anywhere. The elbow goes down and out to her side, `turned` as she is turned on the stage. Her
## head has to be posed already.
func reach_face(turned: Basis) -> void:
	if reach_weight <= 0.0 or reach_place == "":
		if _bones.layout.face_reach_stretch > 0.0: extend_reach(Vector3.ZERO, Vector2.ZERO)
		return
	var head_frame: Transform3D = _bones.moved(_head) * Transform3D(Basis.IDENTITY, _bones.head_centre_at_rest())
	var place: Array = _bones.layout.face_places.get(reach_place, FaceLayout.FACE_PLACES[reach_place])
	var origin: Vector3 = place[0]
	var normal: Vector3 = place[1]
	var target: Vector3 = head_frame * (origin + normal * PAW_OFF_FACE)
	if _bones.layout.face_reach_stretch > 0.0:
		var whole: float = upper_length() + forearm_length()
		var short: float = clampf((shoulder().distance_to(target) - _bones.layout.paw_palm) / whole - 0.97, 0.0, _bones.layout.face_reach_stretch)
		extend_reach(Vector3.ZERO, Vector2.ONE * short * reach_weight)
	_bones.reach(_upper, _lower, _hand, _bones.layout.paw_palm, target, turned * Vector3(side.mirror * 0.8, -1.0, -0.15), reach_weight, _hang)
	_untwist(reach_weight)


## Lengths as built, shoulder to elbow and elbow to wrist.
func upper_length() -> float:
	return _bones.length_between(_upper, _lower)


func forearm_length() -> float:
	return _bones.length_between(_lower, _hand)


## The rig marks the center of the closed grip and its +Y points toward the tip. The rod itself
## starts at its butt and runs along +X. The same frame drives the hold solver and the visible rod.
func designed_rod_in_hand() -> Transform3D:
	var grip_frame: Transform3D = _skeleton.get_bone_global_rest(_bones.find(side.bone("PointerGrip")))
	var along_rod: Vector3 = grip_frame.basis.y.normalized()
	var up: Vector3 = _out_of_palm.cross(along_rod).normalized()
	return Transform3D(Basis(along_rod, up, along_rod.cross(up)), grip_frame.origin - along_rod * BUTT_OUT)


## Where her paw is now against where it was built: what carries the rod from rod_in_hand to the room's
## skeleton space.
func moved_hand() -> Transform3D:
	return _bones.moved(_hand)


## A rod frame (skeleton space) with `point` the place `at` along it from its butt end, lying along
## `along` and turned about that line so that her palm, holding it as rod_in_hand says, faces `palm` as
## nearly as it can. With `from_wrist` it is the line from her wrist to that place on the rod that lies
## along `along`, not the rod itself: for aiming, where her paw has to be is what her arm can reach.
func rod_frame(point: Vector3, at: float, along: Vector3, palm: Vector3, from_wrist: bool = false) -> Transform3D:
	var in_paw: Basis = rod_in_hand.basis.orthonormalized()
	var rod_way: Vector3 = in_paw.x
	if from_wrist:
		rod_way = (rod_in_hand * Vector3(at, 0.0, 0.0) - _bones.rest_origin(_hand)).normalized()
	var paw_palm: Vector3 = (_out_of_palm - rod_way * _out_of_palm.dot(rod_way)).normalized()
	var wanted_way: Vector3 = along.normalized()
	var wanted_palm: Vector3 = palm - wanted_way * palm.dot(wanted_way)
	if wanted_palm.length() < 1e-4:
		wanted_palm = Vector3.UP - wanted_way * wanted_way.y
	wanted_palm = wanted_palm.normalized()
	var from_paw: Basis = Basis(rod_way, paw_palm, rod_way.cross(paw_palm))
	var to_room: Basis = Basis(wanted_way, wanted_palm, wanted_way.cross(wanted_palm))
	var turned_paw: Basis = to_room * from_paw.transposed()
	var basis: Basis = turned_paw * in_paw
	return Transform3D(basis, point - basis.x * at)


## A hold that keeps her arm exactly as it is posed now: where the next move starts from, so it starts
## without a jump whatever the last hold was.
func current_hold() -> Hold:
	var made: Hold = Hold.new(Transform3D.IDENTITY, false, Vector3.DOWN, 0.0)
	for bone: int in PackedInt32Array([_upper, _lower]) + _twists:
		made.posed.append(_skeleton.get_bone_pose_rotation(bone))
	made.wrist = held_wrist if hold_weight > 0.0 else hand
	return made


## Bends the arm for a hold, if it has one: each end of the hold (hold_from, hold_to) is solved for
## her body as it is now, and her arm and wrist are eased between the two by hold_blend, joint by
## joint, so a move from one hold to the next is a person's move and not a slide in a straight line.
## The whole is blended over her arm as its dials have it by hold_weight. Her fingers close by `grip`.
## Called last, after every other reach, so a hold has the arm whatever its dials say; `idle_weight` is
## the idle posture's blend, as pose() had it, so a hold coming in starts from the arm as it was.
func hold(her: Transform3D, idle_weight: float) -> void:
	if hold_weight <= 0.0 or hold_from == null or hold_to == null:
		return
	var moving: PackedInt32Array = PackedInt32Array([_upper, _lower]) + _twists
	var kept: Array[Quaternion] = []
	for bone: int in moving:
		kept.append(_skeleton.get_bone_pose_rotation(bone))
	var dials: Vector3 = _pose_between(hold_from, hold_to, hold_blend, her)
	for i: int in moving.size():
		_skeleton.set_bone_pose_rotation(moving[i], kept[i].slerp(_skeleton.get_bone_pose_rotation(moving[i]), hold_weight))
	if _bones.layout.align_hold_elbow:
		_align_hold_elbow()
	held_wrist = dials
	var fingers_now: float = lerpf(HOLD_OPEN_FINGERS, HOLD_CLOSED_FINGERS, grip)
	var thumb_now: float = lerpf(HOLD_OPEN_THUMB, HOLD_CLOSED_THUMB, grip)
	var wrist_was: Vector3 = hand.lerp(Vector3.ZERO, idle_weight)
	var fingers_were: Vector4 = fingers.lerp(Vector4.ONE * IDLE_FINGERS, idle_weight)
	var thumb_was: float = lerpf(thumb, IDLE_FINGERS, idle_weight)
	_pose_hand(wrist_was.lerp(dials, hold_weight), fingers_were.lerp(Vector4.ONE * fingers_now, hold_weight), lerpf(thumb_was, thumb_now, hold_weight))


## Align the upper arm's hinge with the actual shoulder, elbow and wrist plane after blending.
## Keep the forearm's frame so that the wrist, fingers and pointer stay where the hold put them.
func _align_hold_elbow() -> void:
	var upper_pose: Basis = _skeleton.get_bone_global_pose(_upper).basis.orthonormalized()
	var lower_pose: Basis = _skeleton.get_bone_global_pose(_lower).basis.orthonormalized()
	var upper_axis: Vector3 = (elbow() - shoulder()).normalized()
	var forearm_axis: Vector3 = (wrist() - elbow()).normalized()
	var bend_normal: Vector3 = upper_axis.cross(forearm_axis)
	# Ease the roll in with the grasp. Near straight, the bend plane is ill-defined.
	var roll_weight: float = smoothstep(0.01, 0.45, hold_weight) * smoothstep(0.002, 0.018, bend_normal.length())
	if roll_weight == 0.0:
		return
	var hinge: Vector3 = _bones.moved(_upper).basis * _along_arm.cross(FRONT).normalized()
	var roll: float = hinge.signed_angle_to(bend_normal.normalized(), upper_axis) * roll_weight
	var local_axis: Vector3 = upper_pose.transposed() * upper_axis
	var local_rotation: Quaternion = _skeleton.get_bone_pose_rotation(_upper)
	_skeleton.set_bone_pose_rotation(_upper, local_rotation * Quaternion(local_axis, roll))
	# The twist bones are children of the upper arm. Keep less of the roll near the shoulder.
	for i: int in _twists.size():
		var bone: int = _twists[i]
		var current_twist: Quaternion = _skeleton.get_bone_pose_rotation(bone)
		var share: float = float(i + 1) / float(_twists.size() + 1)
		_skeleton.set_bone_pose_rotation(bone, Quaternion(local_axis, -roll * (1.0 - share)) * current_twist)
	var aligned: Basis = upper_pose.rotated(upper_axis, roll)
	_skeleton.set_bone_pose_rotation(_lower, (aligned.transposed() * lower_pose).get_rotation_quaternion())


## Poses her upper arm and forearm `blend` of the way from hold `from` to hold `to`, joint by joint (each
## solved for her body as it is now), and returns the wrist dials eased the same way.
func _pose_between(from: Hold, to: Hold, blend: float, her: Transform3D) -> Vector3:
	var moving: PackedInt32Array = PackedInt32Array([_upper, _lower]) + _twists
	var kept: Array[Quaternion] = []
	for bone: int in moving:
		kept.append(_skeleton.get_bone_pose_rotation(bone))
	var from_wrist: Vector3 = _solve_hold(from, her)
	if blend <= 0.0 or to == from:
		return from_wrist
	var from_turns: Array[Quaternion] = []
	for i: int in moving.size():
		from_turns.append(_skeleton.get_bone_pose_rotation(moving[i]))
		_skeleton.set_bone_pose_rotation(moving[i], kept[i])
	var to_wrist: Vector3 = _solve_hold(to, her)
	for i: int in moving.size():
		_skeleton.set_bone_pose_rotation(moving[i], from_turns[i].slerp(_skeleton.get_bone_pose_rotation(moving[i]), blend))
	return from_wrist.lerp(to_wrist, blend)


## Where the rod would be (skeleton space) were her arm to take hold `each`, `her` her own frame:
## worked out on her bones and then put back, so nothing is drawn from it.
func rod_for(each: Hold, her: Transform3D) -> Transform3D:
	return rod_between(each, each, 0.0, her)


## Where the rod would be (skeleton space) were her arm `blend` of the way from hold `from` to hold `to`
## as hold() eases it, her fist closed on it as it is now: worked out on her bones and then put back.
func rod_between(from: Hold, to: Hold, blend: float, her: Transform3D) -> Transform3D:
	var moving: PackedInt32Array = PackedInt32Array([_upper, _lower, _hand]) + _twists
	var kept: Array[Quaternion] = []
	for bone: int in moving:
		kept.append(_skeleton.get_bone_pose_rotation(bone))
	var dials: Vector3 = _pose_between(from, to, blend, her)
	_bones.turn(_hand, _wrist_turns(dials))
	var rod: Transform3D = _bones.moved(_hand) * rod_in_hand
	for i: int in moving.size():
		_skeleton.set_bone_pose_rotation(moving[i], kept[i])
	return rod


## Poses her upper arm and forearm for one hold and returns the wrist dials it wants.
func _solve_hold(each: Hold, her: Transform3D) -> Vector3:
	if not each.posed.is_empty():
		var moving: PackedInt32Array = PackedInt32Array([_upper, _lower]) + _twists
		for i: int in moving.size():
			_skeleton.set_bone_pose_rotation(moving[i], each.posed[i])
		return each.wrist
	if each.her and each.on_chest:
		her = _bones.moved(_chest)
	var elbow_way: Vector3 = her.basis * each.elbow
	if each.aims:
		return _solve_aim(each, her, elbow_way)
	var rod: Transform3D = her * each.rod if each.her else each.rod
	var wanted: Basis = (rod * rod_in_hand.affine_inverse()).basis.orthonormalized()
	var anchor_target: Vector3 = rod * Vector3(each.anchor, 0.0, 0.0)
	var anchor_in_paw: Vector3 = rod_in_hand * Vector3(each.anchor, 0.0, 0.0) - _bones.rest_origin(_hand)
	var paw: Basis = wanted
	var dials: Vector3 = Vector3.ZERO
	for _iteration: int in HOLD_ROUNDS:
		_bones.reach(_upper, _lower, _hand, 0.0, anchor_target - paw * anchor_in_paw, elbow_way, 1.0, _hang)
		_untwist(1.0)
		var forearm: Basis = _bones.moved(_lower).basis.orthonormalized()
		dials = wrist_dials(forearm.inverse() * wanted)
		paw = forearm * MsWaterBones.turned(_wrist_turns(dials))
		# What her wrist could not do is given up, not asked for again: aiming afresh at the turn wanted
		# would swing her arm back and forth between two answers. So the anchor lands, and only the
		# rod's direction gives way.
		wanted = paw
	return dials


## An aiming hold: with her wrist turned by its dials, the rod's tip is fixed to her forearm, so her
## arm is a limb of two bones whose second runs from her elbow to the tip. The triangle of shoulder,
## elbow and tip is solved as MsWaterBones.reach solves a limb; her forearm is then turned so the tip
## lies on that line and, about the line, so her palm faces the hold's `palm` as nearly as it can.
func _solve_aim(each: Hold, her: Transform3D, elbow_way: Vector3) -> Vector3:
	var turns: Basis = MsWaterBones.turned(_wrist_turns(each.wrist))
	var elbow_rest: Vector3 = _bones.rest_origin(_lower)
	var wrist_rest: Vector3 = _bones.rest_origin(_hand)
	# Elbow to tip and the line out of her palm, in her forearm's frame as built.
	var to_tip: Vector3 = wrist_rest - elbow_rest + turns * (rod_in_hand * Vector3(each.anchor, 0.0, 0.0) - wrist_rest)
	var palm_out: Vector3 = turns * _out_of_palm
	var target: Vector3 = her * each.tip if each.her else each.tip
	var shoulder_at: Vector3 = shoulder()
	var upper_long: float = upper_length()
	var lower_long: float = to_tip.length()
	var span: float = clampf(shoulder_at.distance_to(target), absf(upper_long - lower_long) + 0.01, upper_long + lower_long - 0.01)
	var toward: Vector3 = (target - shoulder_at).normalized()
	var bend_direction: Vector3 = (elbow_way - toward * elbow_way.dot(toward)).normalized()
	var at_root: float = acos(clampf((upper_long * upper_long + span * span - lower_long * lower_long) / (2.0 * upper_long * span), -1.0, 1.0))
	var elbow_at: Vector3 = shoulder_at + (toward * cos(at_root) + bend_direction * sin(at_root)) * upper_long
	# The upper arm swung to the elbow, without rolling, from where it hangs (as MsWaterBones.reach swings it).
	var hanging: Vector3 = _hang * (elbow_rest - _bones.rest_origin(_upper)).normalized()
	var shoulder_bone: int = _skeleton.get_bone_parent(_upper)
	var shoulder_turned: Basis = (_skeleton.get_bone_global_pose(shoulder_bone).basis * _skeleton.get_bone_global_rest(shoulder_bone).basis.inverse()).orthonormalized()
	var upper_swing: Quaternion = Quaternion(hanging, (shoulder_turned.inverse() * (elbow_at - shoulder_at)).normalized())
	_bones.blend_to_swing(_upper, upper_swing * _hang, 1.0)
	_untwist(1.0)
	# The forearm: elbow-to-tip onto the line to the target, rolled so her palm faces `palm`.
	var line: Vector3 = (shoulder_at + toward * span - elbow_at).normalized()
	var palm_want: Vector3 = her.basis * each.palm
	var from_frame: Basis = _frame_along(to_tip.normalized(), palm_out)
	var to_frame: Basis = _frame_along(line, palm_want)
	var forearm_moved: Basis = to_frame * from_frame.transposed()
	var above: Basis = _skeleton.get_bone_global_pose(_upper).basis.orthonormalized()
	var global_rot: Basis = forearm_moved * _skeleton.get_bone_global_rest(_lower).basis.orthonormalized()
	_skeleton.set_bone_pose_rotation(_lower, (above.inverse() * global_rot).get_rotation_quaternion())
	return each.wrist


## How far an aiming hold with wrist dials `wrist` can put the point `anchor` along the rod from her
## shoulder, her arm straight: her upper arm and the line from her elbow to that point.
func aim_reach(wrist_values: Vector3, anchor: float) -> float:
	var turns: Basis = MsWaterBones.turned(_wrist_turns(wrist_values))
	var wrist_rest: Vector3 = _bones.rest_origin(_hand)
	var to_point: Vector3 = wrist_rest - _bones.rest_origin(_lower) + turns * (rod_in_hand * Vector3(anchor, 0.0, 0.0) - wrist_rest)
	return upper_length() + to_point.length()


## A frame whose first axis is `along` and whose second is `toward` made square to it.
static func _frame_along(along: Vector3, toward: Vector3) -> Basis:
	var second: Vector3 = toward - along * toward.dot(along)
	if second.length() < 1e-4:
		second = Vector3.UP - along * along.y
	second = second.normalized()
	return Basis(along, second, along.cross(second))


## The wrist dials (as `hand`) that turn her paw by `turn` from her forearm, as nearly as their ranges
## allow. `turn` is about model-space axes as they lie at rest; her wrist turns about its forearm,
## then toward the palm, then sideways about the line out of the palm (_pose_hand), so it is taken
## apart in that order (an x-y-z Euler decomposition in the frame of those three axes).
func wrist_dials(turn: Basis) -> Vector3:
	# Along the forearm, the knuckle axis and into the palm: a right-handed frame, so a turn about the
	# third is the turn about the line out of the palm the other way round.
	var frame: Basis = Basis(_along_forearm, _knuckle, -_out_of_palm)
	var m: Basis = frame.transposed() * turn * frame
	# m = Rx(a) Ry(b) Rz(c); m's row 0 column 2 is sin(b). (Godot's Basis columns are x, y, z.)
	var b: float = asin(clampf(m.z.x, -1.0, 1.0))
	var a: float = atan2(-m.z.y, m.z.z)
	var c: float = atan2(-m.y.x, m.x.x)
	var sideways: float = -rad_to_deg(c) * _toward_thumb
	var wanted: Vector3 = Vector3(rad_to_deg(a) / (side.mirror * HAND_TWIST_DEGREES), rad_to_deg(b) / HAND_BEND_DEGREES,
		sideways / (HAND_TOWARD_THUMB_DEGREES if sideways > 0.0 else HAND_TOWARD_LITTLE_DEGREES))
	return wanted.clamp(-Vector3.ONE, Vector3.ONE)


## The wrist's turns for dials `wrist` (as `hand`), about model-space axes as they lie at rest, outermost first.
func _wrist_turns(wrist_values: Vector3) -> Array[Turn]:
	var sideways: float = wrist_values.z * (HAND_TOWARD_THUMB_DEGREES if wrist_values.z > 0.0 else HAND_TOWARD_LITTLE_DEGREES)
	return [
		Turn.new(_along_forearm, side.mirror * wrist_values.x * HAND_TWIST_DEGREES), Turn.new(_knuckle, wrist_values.y * HAND_BEND_DEGREES),
		Turn.new(_out_of_palm, _toward_thumb * sideways),
	]


## Where her wrist and elbow are (skeleton space), as posed.
func wrist() -> Vector3:
	return _skeleton.get_bone_global_pose(_hand).origin


func elbow() -> Vector3:
	return _skeleton.get_bone_global_pose(_lower).origin


func shoulder() -> Vector3:
	return _skeleton.get_bone_global_pose(_upper).origin


## Takes the roll back out of the upper arm's twist bones, for an arm that has been bent to reach something.
func _untwist(weight: float) -> void:
	for twist_bone: int in _twists:
		_bones.ease_to_rest(twist_bone, weight)


## A twist rolls her arm about its own length, which aims where the elbow folds. The roll is not made
## at the shoulder, where her sleeve is sewn to the robe and would be wrung: it grows in equal steps
## along her upper arm, a twist bone for each step, and is whole from the elbow on. Her forearm and
## hand go exactly where a rolled arm would put them.
func _pose_arm(raised: float, forwards: float, bent: float, twisted: float) -> void:
	# Forward swings the arm round to her front about the upright; back is a straight swing behind her.
	var turns: Array[MsWaterBones.Turn] = [
		Turn.new(FRONT, side.mirror * raised * RAISE_DEGREES), Turn.new(Vector3.UP, -side.mirror * maxf(forwards, 0.0) * FORWARD_DEGREES),
		Turn.new(Vector3.RIGHT, maxf(-forwards, 0.0) * BACK_DEGREES),
	]
	# (A turn too small to have an axis is none.)
	if unbent.get_axis().length() > 1e-6:
		turns.push_front(Turn.new(unbent.get_axis(), rad_to_deg(unbent.get_angle())))
	# A walking swing is a straight swing forward and back, made first (only arms hanging free swing).
	if swing != 0.0:
		turns.append(Turn.new(Vector3.RIGHT, -swing * SWING_DEGREES))
	# Her arm is built level. Before anything else it is turned down to hang, the dials' zero.
	turns.append(Turn.new(FRONT, _hang_degrees))
	_bones.turn(_upper, turns)
	var roll: float = side.mirror * twisted * TWIST_DEGREES
	for step: int in range(1, _twists.size() + 1):
		_bones.turn(_twists[step - 1], [Turn.new(_along_arm, roll * float(step) / float(_twists.size() + 1))])
	# The elbow hinges about the axis that carries the forearm toward her front (before any twist).
	_bones.turn(_lower, [Turn.new(_along_arm, roll), Turn.new(_along_arm.cross(FRONT).normalized(), bent * BEND_DEGREES)])


## Poses the wrist and fingers. The hand's own directions are read from its rest pose: along the
## forearm, out of the palm, and the knuckle axis the fingers curl about. The roll is outermost, as
## it is the forearm's; the paw then bends toward the palm and last sideways, about the line out of its palm.
func _pose_hand(wrist_values: Vector3, curls: Vector4, thumb_curl: float) -> void:
	_bones.turn(_hand, _wrist_turns(wrist_values))
	if _finger_bones.is_empty():
		return
	for i: int in FINGER_NAMES.size():
		var curl: float = _curl_degrees(curls[i])
		_bones.turn(_finger_bones[i * 2], [Turn.new(_knuckle, curl)])
		_bones.turn(_finger_bones[i * 2 + 1], [Turn.new(_knuckle, curl)])
	# The thumb folds across the palm, or opens away from the fingers in the plane of the palm.
	_bones.turn(_thumb_proximal, [Turn.new(_thumb_open, maxf(-thumb_curl, 0.0) * 35.0), Turn.new(_thumb_fold, _curl_degrees(thumb_curl) * 0.7)])
	_bones.turn(_thumb_distal, [Turn.new(_thumb_fold, _curl_degrees(thumb_curl) * 0.8)])


func _curl_degrees(curl: float) -> float:
	if curl >= 0.0:
		return lerpf(FINGER_RELAXED_DEGREES, FINGER_FIST_DEGREES, curl)
	return FINGER_RELAXED_DEGREES * (1.0 + curl)
