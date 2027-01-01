extends RefCounted

const MsWaterBody = preload("body_mechanics.gd").MsWaterBody
## Where she stands and how she aims when she uses her pointer: plain rules, no nodes. MsWaterPointer
## plays them. Places are in the skeleton's space (the room as she is built: x toward screen right,
## y up, z toward the front, in head radii); her own frame is MsWaterBody.on_floor's.
##
## How a person uses a pointer at a blackboard: she stands beside the board, out of the class's way,
## body open to the class, and reaches the stick out to the board with the arm on the board's side; she
## aims it with her arm and wrist together, touches the tip to a thing within reach (a tap or two to make
## the class look) or holds the stick pointing at one further off, and looks at it herself; she knocks
## the frame to call for attention. Between points she rests it in both hands, slanted across her front.

## At the shelf she faces along the board, side-on to the class, with her left hand toward
## the free handle and her feet clear of the board's near foot.
const FACING_SHELF: float = PI * 0.5
## Where she stands relative to the grip, short of it along the board and out toward the class.
const SHELF_BACK: float = 1.19
const SHELF_OUT: float = 0.95
## Once she holds it she teaches from one spot, beside the board's near edge (screen left), turned
## TEACHING_HEADING toward the board (about three-quarters to the class), and stays there: she never
## walks to point. From there no part of her covers the board's drawing as the class sees it.
const TEACHING_SPOT: Vector2 = Vector2(-0.4, 0.9)
const TEACHING_HEADING: float = 0.6
## A place is within natural reach when the tip can get there with her elbow neither folded as far as
## it goes nor straight: REACH_SPARE inside both. Nearer or further she aims the stick at it.
const REACH_SPARE: float = 0.2
## Aiming at a place beyond her reach, the tip is held this far from her shoulder toward it (her elbow
## half bent: about midway between folded and straight with the stick 3.5 long), and the stick's line,
## extended, passes through the place.
const AIM_REACH: float = 3.8
## A frame tap knocks the tip on the board's frame at its near side, this far below her shoulder if she can
## reach it there; FRAME_TAP_STEPS places down that side and along the bottom are tried in turn (frame_point).
const FRAME_TAP_DROP: float = 0.3
const FRAME_TAP_STEPS: int = 8
## And her elbow this much further open than not folded (her fist out in front of her, the stick's butt end clear of
## her hip and the root of her tail).
const FRAME_TAP_OPEN: float = 0.4
## The tip rests this far in front of the board when it points; a tap touches it to TAP_TOUCH and
## draws it back to TAP_LIFT, each way in TAP_SECONDS.
const STANDOFF: float = 0.03
const TAP_TOUCH: float = 0.005
const TAP_LIFT: float = 0.15
const TAP_SECONDS: float = 0.13
## The ring on the board fades in over this, or the pointing's own time if shorter.
const MARK_SECONDS: float = 0.3
## Aiming: her elbow goes down and back, her palm faces her front (thumb up, as a stick is held out
## to the side), and her wrist bends sideways toward her little finger, nearly as far as it goes, to
## bring the stick (square across her fist) nearer the line of her forearm: a little less for a high
## place (the stick then rises from her fist). The further it bends, the further the tip reaches. Her
## wrist does not roll.
const AIM_ELBOW: Vector3 = Vector3(0.5, -1.0, -0.5)
const AIM_ELBOW_FOLDED: Vector3 = Vector3(1.0, 0.0, 0.5)
const AIM_FOLD_SPAN: float = 0.8
const NEAR_WRIST_STEP: float = 0.05
const AIM_PALM: Vector3 = Vector3(0.0, 0.0, 1.0)
const AIM_SIDE_HIGH: float = -0.75
const AIM_SIDE_LOW: float = -1.0
## The trainer points with the elbow down, the palm turned toward the class and a softer wrist.
const TRAINER_AIM_ELBOW: Vector3 = Vector3(0.15, -1.0, -0.5)
const TRAINER_AIM_PALM: Vector3 = Vector3(-0.45, 0.42, 0.78)
const TRAINER_WRIST_ROLL: float = -0.32
const TRAINER_WRIST_BEND: float = -0.18
## How far above and below her shoulder a place is high or low, for the wrist's bend.
const AIM_HEIGHT: float = 1.6


## How the rod is aimed: which way her palm faces and which way her elbow goes (her own frame), and
## her wrist's dials (as BodyArm.hand).
class Aim:
	var palm: Vector3
	var elbow: Vector3
	var wrist: Vector3


## Where she stands to take the pointer or lay it down, for the place her palm closes on it (the room).
static func shelf_spot(grip: Vector3) -> Vector2:
	return Vector2(grip.x - SHELF_BACK, grip.z + SHELF_OUT)


## Is `target` (skeleton space) within natural reach of her `shoulder`, her upper arm `upper` long and
## her elbow `lower` from the tip (BodyArm.aim_reach less the upper arm)?
static func within_reach(target: Vector3, shoulder: Vector3, upper: float, lower: float) -> bool:
	var reach: float = shoulder.distance_to(target)
	return reach >= absf(lower - upper) + REACH_SPARE and reach <= upper + lower - REACH_SPARE


## Where the tip goes to aim at `target` beyond her reach: toward it from her shoulder AIM_REACH out (and
## never past it). Nothing on the drawing is too near for her from her teaching spot once her wrist is
## bent for it (near_wrist; measured over a 33 by 19 grid of places), so only places too far are aimed at.
static func aim_point(target: Vector3, shoulder: Vector3) -> Vector3:
	return shoulder + (target - shoulder).normalized() * minf(AIM_REACH, shoulder.distance_to(target) - STANDOFF)


## Her wrist's sideways dial (as Aim.wrist.z) to aim at a place `distance` from her shoulder, her upper arm
## `upper` long, starting from `side` (aim's): bent toward her little finger the stick lies near the line
## of her forearm and its tip reaches far; a place nearer than that lets her touch (within_reach's lower
## bound) is reached with her wrist bent less, or toward her thumb, in NEAR_WRIST_STEP steps, the stick then
## standing further out of her fist's line, as a person holds a stick to touch something close. `lower_for`
## gives her elbow's distance from the tip for a dial. As far as 1 (toward her thumb) at most.
static func near_wrist(distance: float, upper: float, side: float, lower_for: Callable) -> float:
	while side < 1.0:
		var lower: float = lower_for.call(side)
		if distance >= absf(lower - upper) + REACH_SPARE:
			break
		side = minf(side + NEAR_WRIST_STEP, 1.0)
	return side


## Which way her elbow goes to aim at `target` (her own frame, as Aim.elbow): down and back (AIM_ELBOW), and
## out to her side and forward (AIM_ELBOW_FOLDED) as the place comes within AIM_FOLD_SPAN of the nearest she
## can hold the tip (within_reach's lower bound). There her elbow is folded nearly as far as it goes: with her
## elbow down and back her forearm and the stick would run across her middle and the stick's butt end into
## her back and the root of her tail; out to her side and forward, her fist is in front of her and the butt
## end clear of her.
static func aim_elbow(target: Vector3, shoulder: Vector3, upper: float, lower: float) -> Vector3:
	var nearest: float = absf(lower - upper) + REACH_SPARE
	var folded: float = clampf(1.0 - (shoulder.distance_to(target) - nearest) / AIM_FOLD_SPAN, 0.0, 1.0)
	return AIM_ELBOW.lerp(AIM_ELBOW_FOLDED, folded)


## Where she knocks the board's frame: on the front of its near side, at the height of her shoulder less
## FRAME_TAP_DROP if she can reach it there, else lower down that side, else along the frame's bottom
## from that corner: the first place within her reach (within_reach) with her elbow not folded (at least
## AIM_FOLD_SPAN beyond the nearest she can hold the tip: folded, her fist comes back into her shoulder).
## From her teaching spot the near side is nearer than that all the way up, so she knocks the frame's
## bottom a little way along from its near corner. The drawing area's corners are
## given as `low_near` (bottom, her side), `high_near` (top, her side) and `low_far` (bottom, far side);
## the frame is `frame_width` wide and stands `proud` in front of the drawing, which faces `facing`.
static func frame_point(low_near: Vector3, high_near: Vector3, low_far: Vector3, facing: Vector3, frame_width: float, proud: float,
		shoulder: Vector3, upper: float, lower: float) -> Vector3:
	var side: Vector3 = low_near + (low_near - low_far).normalized() * frame_width * 0.5 + facing * proud
	var down: Vector3 = (low_near - high_near).normalized()
	var start: float = clampf(high_near.y - (shoulder.y - FRAME_TAP_DROP), 0.0, high_near.distance_to(low_near))
	var candidates: PackedVector3Array = []
	for step: int in FRAME_TAP_STEPS + 1:
		var along: float = lerpf(start, high_near.distance_to(low_near) + frame_width * 0.5, float(step) / FRAME_TAP_STEPS)
		candidates.append(side + (high_near - low_near).normalized() * (high_near.distance_to(low_near) - along))
	var bottom: Vector3 = low_near + down * frame_width * 0.5 + facing * proud
	for step: int in FRAME_TAP_STEPS + 1:
		candidates.append(bottom + (low_far - low_near) * (0.4 * float(step) / FRAME_TAP_STEPS))
	for candidate: Vector3 in candidates:
		if within_reach(candidate, shoulder, upper, lower) and shoulder.distance_to(candidate) >= absf(lower - upper) + REACH_SPARE + AIM_FOLD_SPAN + FRAME_TAP_OPEN:
			return candidate
	return candidates[-1]


## How to aim the rod's tip at `target` (skeleton space) from her `shoulder`.
static func aim(target: Vector3, shoulder: Vector3, trainer: bool = false) -> Aim:
	var result: Aim = Aim.new()
	var high: float = clampf((target.y - shoulder.y) / AIM_HEIGHT * 0.5 + 0.5, 0.0, 1.0)
	result.wrist = Vector3(0.0, 0.0, lerpf(AIM_SIDE_LOW, AIM_SIDE_HIGH, high))
	result.palm = AIM_PALM
	result.elbow = AIM_ELBOW
	if trainer:
		result.elbow = TRAINER_AIM_ELBOW
		result.palm = TRAINER_AIM_PALM
		result.wrist.x = TRAINER_WRIST_ROLL
		result.wrist.y = TRAINER_WRIST_BEND
	return result


## Her head_turn and head_nod dials to look at `target` (skeleton space) standing in her own frame
## `her`: her head's middle is at her own (0, 0, 0) as built. Each is kept within its dial.
static func look(target: Vector3, her: Transform3D) -> Vector2:
	var angles: Vector2 = look_angles(target, her)
	return Vector2(clampf(angles.x / MsWaterBody.HEAD_TURN_DEGREES, -1.0, 1.0), clampf(angles.y / MsWaterBody.HEAD_NOD_DEGREES, -1.0, 1.0))


static func look_angles(target: Vector3, her: Transform3D) -> Vector2:
	var seen: Vector3 = her.affine_inverse() * target
	var across: float = atan2(seen.x, seen.z)
	var up: float = atan2(seen.y, Vector2(seen.x, seen.z).length())
	return Vector2(rad_to_deg(across), rad_to_deg(up))


## The same look in world space, including the scale and facing of a seated character.
static func look_at(body: MsWaterBody, target: Vector3) -> Vector2:
	return look(target, look_frame(body))


static func look_frame(body: MsWaterBody) -> Transform3D:
	var frame: Transform3D = body.skeleton.global_transform * body.own_frame()
	frame.origin = body.head_mount.global_position
	return frame
