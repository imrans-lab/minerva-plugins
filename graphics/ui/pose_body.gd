extends RefCounted
## A person of rigid links, in metres. It stands on the floor (y = 0) and faces +Z, so
## its right side is at -X.
##
## `dragged` gives a new body; it always starts from the body before the drag, so a drag
## back to where it began gives back the same pose.

const PoseBody = preload("pose_body.gd")

enum Point { HEAD, FACE, CHEST, R_SHOULDER, L_SHOULDER, HIPS, R_ELBOW, L_ELBOW, R_HAND, L_HAND,
	R_KNEE, L_KNEE, R_FOOT, L_FOOT }
enum Limb { R_ARM, L_ARM, R_LEG, L_LEG }

## The points that can be pinned: elbows, knees, hands and feet.
const FIRST_PINNABLE: int = Point.R_ELBOW
const LINK_NAMES: Array[String] = ["Right upper arm", "Right forearm", "Left upper arm", "Left forearm",
	"Right thigh", "Right shin", "Left thigh", "Left shin"]
const NAMES: Array[String] = ["Head", "Face", "Chest", "Right shoulder", "Left shoulder", "Hips",
	"Right elbow", "Left elbow", "Right hand", "Left hand", "Right knee", "Left knee", "Right foot", "Left foot"]

const SPINE: float = 0.52
const SHOULDER: Vector3 = Vector3(0.19, -0.02, 0.0)
const HIP: Vector3 = Vector3(0.1, 0.0, 0.0)
## From the neck, in the head's own directions.
const CROWN: Vector3 = Vector3(0.0, 0.28, 0.0)
const NOSE: Vector3 = Vector3(0.0, 0.13, 0.1)
const EYE: Vector3 = Vector3(0.034, 0.17, 0.085)
const EAR: Vector3 = Vector3(0.08, 0.145, 0.0)
const UPPER: Array[float] = [0.29, 0.29, 0.44, 0.44]
const LOWER: Array[float] = [0.26, 0.26, 0.42, 0.42]
## Heights above the floor below which they cannot go.
const LOWEST_FOOT: float = 0.08
const LOWEST_HAND: float = 0.03
const LOWEST_HIPS: float = 0.12
const LOWEST_KNEE: float = 0.05
## A foot lower than this stands on the floor.
const STANDS: float = 0.1

## A pinned place may be this far out of reach.
const SLACK: float = 0.004
const PIN_SLACK: float = 0.01
## Never quite straight, so that it stays clear which way a limb bends.
const LONGEST: float = 0.998
const MOST_BENT: float = deg_to_rad(150.0)
## How far an elbow or knee may point away from its natural side when a hand or foot is
## dragged, and where bending fades out altogether.
const SIDE_LIMIT: Array[float] = [deg_to_rad(105.0), deg_to_rad(75.0)]
const FADE_FROM: Array[float] = [deg_to_rad(115.0), deg_to_rad(85.0)]
const FADE_TO: Array[float] = [deg_to_rad(165.0), deg_to_rad(125.0)]
## Directions of an upper arm or thigh: at most this far back, inward and up, as shares of 1.
const MOST_BACK: Array[float] = [0.75, 0.6]
const MOST_IN: Array[float] = [0.75, 0.5]
const MOST_UP: Array[float] = [1.0, 0.6]
const MOST_TWISTED: float = 1.0
## Leaning forward, back and to a side.
const LEANS: Vector3 = Vector3(1.45, 0.6, 0.75)
## Of the head: looking to a side, up or down, and tilting.
const HEAD_TURNS: Vector3 = Vector3(0.9, 1.3, 0.6)
## The face is so near to the neck that it is turned as if by a longer lever.
const FACE_LEVER: float = 0.3

var hips: Vector3 = Vector3(0.0, 0.93, 0.0)
var chest: Basis = Basis.IDENTITY
var head: Basis = Basis.IDENTITY
## Elbows and knees, then hands and feet, in the order of `Limb`.
var middles: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var ends: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
## Points that stay where they are when something else moves.
var pins: Array[Point] = []


## Standing, with the arms a little away from the body.
func _init() -> void:
	for limb: int in 4:
		var side := _side(limb)
		ends[limb] = (Vector3(0.27 * side, 0.93, 0.06) if limb < 2 else Vector3(0.12 * side, LOWEST_FOOT, 0.0))
		_reach(limb, ends[limb], Vector3.ZERO)


func copy() -> PoseBody:
	var other := PoseBody.new()
	other.hips = hips
	other.chest = chest
	other.head = head
	other.middles = middles.duplicate()
	other.ends = ends.duplicate()
	other.pins = pins.duplicate()
	return other


## A whole pose at once, for `PoseStarts`.
func set_up(at: Vector3, lean: Vector3, look: Vector2, hands: Array, elbows: Array, feet: Array) -> void:
	hips = at
	chest = (Basis(Vector3.RIGHT, lean.x) * Basis(Vector3.BACK, lean.y) * Basis(Vector3.UP, lean.z)).orthonormalized()
	_set_head(Vector3(look.x, look.y, 0.0))
	for limb: int in 4:
		if limb < 2:
			_reach(limb, hands[limb], elbows[limb])
		else:
			_reach(limb, feet[limb - 2], Vector3.ZERO)


## The same pose the other way round, as in a mirror: what the right hand did, the left does.
func mirrored() -> PoseBody:
	var other := PoseBody.new()
	var turn := func(place: Vector3) -> Vector3: return place * Vector3(-1.0, 1.0, 1.0)
	var turned := func(on: Basis) -> Basis: return Basis(-turn.call(on.x), turn.call(on.y), turn.call(on.z))
	other.hips = turn.call(hips)
	other.chest = turned.call(chest)
	other.head = turned.call(head)
	for limb: int in 4:
		var from := limb + 1 if limb % 2 == 0 else limb - 1
		other.middles[limb] = turn.call(middles[from])
		other.ends[limb] = turn.call(ends[from])
	for pin: Point in pins:
		# Points of the right side are even from the elbows on, those of the left are odd.
		other.pins.append((pin + (1 if (pin - FIRST_PINNABLE) % 2 == 0 else -1)) as Point)
	return other


## The same body with this point pinned, or no longer.
func with_pin(point: Point, on: bool) -> PoseBody:
	var other := copy()
	other.pins.erase(point)
	if on:
		other.pins.append(point)
	return other


func _is_middle_pinned(limb: int) -> bool:
	return [Point.R_ELBOW, Point.L_ELBOW, Point.R_KNEE, Point.L_KNEE][limb] in pins


func _is_end_pinned(limb: int) -> bool:
	return [Point.R_HAND, Point.L_HAND, Point.R_FOOT, Point.L_FOOT][limb] in pins


func neck() -> Vector3:
	return hips + chest.y * SPINE


## The shoulder or hip where a limb begins.
func root(limb: int) -> Vector3:
	var side := _side(limb)
	if limb < 2:
		return neck() + chest * (SHOULDER * Vector3(side, 1.0, 1.0))
	return hips + HIP * side


## A place of the head, on the person's right (-1) or left (1) side.
func on_head(place: Vector3, side: float = 1.0) -> Vector3:
	return neck() + head * (place * Vector3(side, 1.0, 1.0))


func place(point: Point) -> Vector3:
	match point:
		Point.HEAD:
			return on_head(CROWN)
		Point.FACE:
			return on_head(NOSE)
		Point.CHEST:
			return neck()
		Point.R_SHOULDER:
			return root(Limb.R_ARM)
		Point.L_SHOULDER:
			return root(Limb.L_ARM)
		Point.HIPS:
			return hips
	return middles[_limb_of(point)] if _is_middle(point) else ends[_limb_of(point)]


## The body after this point was dragged to `to`. `viewer` points at the camera: what a
## flat drag cannot say, how far away the point ends, then follows from the link's length.
## It is zero when the drag itself went nearer or farther.
func dragged(point: Point, to: Vector3, viewer: Vector3) -> PoseBody:
	var from := place(point)
	return _while_pins_hold(func(share: float) -> PoseBody: return _dragged(point, from.lerp(to, share), viewer), point)


## What `moved` gives for the whole way, or for as much of it as leaves the pins in place.
## The point that is dragged may move although it is pinned.
func _while_pins_hold(moved: Callable, dragged_point: int = -1) -> PoseBody:
	var found: Array[PoseBody] = [self]
	_as_far_as_possible(func(share: float) -> bool:
		var after: PoseBody = moved.call(share)
		for pin: Point in pins:
			if pin != dragged_point and after.place(pin).distance_to(place(pin)) > PIN_SLACK:
				return false
		found[0] = after
		return true)
	return found[0]


func _dragged(point: Point, to: Vector3, viewer: Vector3) -> PoseBody:
	var after := copy()
	var from := place(point)
	match point:
		Point.HEAD:
			after._tilt_head(_swing(_aimed(from - neck(), to - neck(), viewer, chest.z), from - neck()) * head.y)
		Point.FACE:
			var lever := head.z * FACE_LEVER
			after._look(_aimed(lever, lever + to - from, viewer, head.z))
		Point.CHEST:
			after._turn_chest(_aimed(from - hips, to - hips, viewer, Vector3.BACK).normalized(), _twist(), self)
		Point.R_SHOULDER, Point.L_SHOULDER:
			var before := (from - neck()).slide(chest.y)
			var now := _aimed(before, (to - neck()).slide(chest.y), viewer.slide(chest.y), chest.z).slide(chest.y)
			if now.length() > 0.001:
				# Far beyond the limit it comes back, so that it does not flip to the other side.
				var by := before.signed_angle_to(now, chest.y)
				by = signf(by) * minf(absf(by), (PI - absf(by)) * 2.0)
				after._turn_chest(chest.y, _twist() + by, self)
		Point.HIPS:
			after._move_hips(to, self)
		_:
			var limb := _limb_of(point)
			if _is_middle(point) and _is_end_pinned(limb):
				after._swivel(limb, to, viewer)
			elif _is_middle(point):
				after._point_upper(limb, _aimed(from - root(limb), to - root(limb), viewer, _front(limb)))
			elif _is_middle_pinned(limb):
				after._point_lower(limb, _aimed(from - middles[limb], to - middles[limb], viewer, _lower_front(limb)))
			else:
				to.y = maxf(to.y, _lowest(limb))
				after._reach(limb, to, _bend_of(limb, to))
	return after


## The body after a limb was grabbed at `from` and dragged to `to`. What is grabbed
## swings around the joint above it: a forearm around the elbow, a whole arm around the
## shoulder.
func swung(limb: int, is_lower: bool, from: Vector3, to: Vector3, viewer: Vector3) -> PoseBody:
	return _while_pins_hold(func(share: float) -> PoseBody: return _swung_by(limb, is_lower, from, from.lerp(to, share), viewer))


func _swung_by(limb: int, is_lower: bool, from: Vector3, to: Vector3, viewer: Vector3) -> PoseBody:
	var after := copy()
	var joint := middles[limb] if is_lower else root(limb)
	var lever := (ends[limb] - joint) if is_lower else (middles[limb] - joint)
	# Grabbed close to the joint it would whirl around.
	lever = lever.normalized() * maxf(from.distance_to(joint), lever.length() * 0.35)
	if _is_end_pinned(limb):
		if not _is_middle_pinned(limb):
			after._swivel(limb, middles[limb] + (to - from) * 2.0, viewer)
	elif is_lower:
		after._point_lower(limb, _aimed(lever, lever + to - from, viewer, _lower_front(limb)))
	elif not _is_middle_pinned(limb):
		var aim := after._swung(limb, _aimed(lever, lever + to - from, viewer, _front(limb)).normalized())
		after.middles[limb] = joint + aim * UPPER[limb]
		after._point_lower(limb, _swing(aim, lever) * (ends[limb] - middles[limb]))
	return after


static func _side(limb: int) -> float:
	return -1.0 if limb % 2 == 0 else 1.0


static func _is_middle(point: Point) -> bool:
	return point in [Point.R_ELBOW, Point.L_ELBOW, Point.R_KNEE, Point.L_KNEE]


static func _limb_of(point: Point) -> int:
	return {Point.R_ELBOW: Limb.R_ARM, Point.R_HAND: Limb.R_ARM, Point.L_ELBOW: Limb.L_ARM, Point.L_HAND: Limb.L_ARM,
		Point.R_KNEE: Limb.R_LEG, Point.R_FOOT: Limb.R_LEG, Point.L_KNEE: Limb.L_LEG, Point.L_FOOT: Limb.L_LEG}[point]


static func _lowest(limb: int) -> float:
	return LOWEST_HAND if limb < 2 else LOWEST_FOOT


func _front(limb: int) -> Vector3:
	return chest.z if limb < 2 else Vector3.BACK


## A shin that is dragged in towards the knee goes back, a forearm forward.
func _lower_front(limb: int) -> Vector3:
	return chest.z if limb < 2 else Vector3.FORWARD


## The side to which an elbow or knee naturally points.
func _natural(limb: int) -> Vector3:
	return chest * Vector3(0.5 * _side(limb), -0.2, -0.85) if limb < 2 else Vector3(0.15 * _side(limb), 0.3, 1.0)


## Where a link of fixed length points after a drag across the screen. Dragged in towards
## its joint, it does not get shorter but turns to or from the viewer, as in a photo.
static func _aimed(from: Vector3, to: Vector3, viewer: Vector3, front: Vector3) -> Vector3:
	var long := from.length()
	if viewer.length() < 0.1:
		return to.normalized() * long if to.length() > 0.001 else from
	viewer = viewer.normalized()
	var deep := from.dot(viewer)
	var flat_from := from - viewer * deep
	var flat := to.slide(viewer)
	# It keeps to the side where it is; when it is on neither, it goes to the person's front.
	var way := signf(deep)
	var share := 1.0
	if absf(deep) < long * 0.25:
		way = 1.0 if front.dot(viewer) > 0.0 else -1.0
		share = smoothstep(0.2, 0.6, absf(front.dot(viewer)))
	# Straight across its joint it must swing past on one side, also seen from the side.
	var depth := way * maxf(share, 1.0 - smoothstep(0.0, long * 0.5, flat.length())) \
		* sqrt(maxf(long * long - flat.length_squared(), 0.0))
	var depth_from := way * maxf(share, 1.0 - smoothstep(0.0, long * 0.5, flat_from.length())) \
		* sqrt(maxf(long * long - flat_from.length_squared(), 0.0))
	# No jump at the start, when it was not exactly there.
	depth += (deep - depth_from) * maxf(1.0 - flat.distance_to(flat_from) / (long * 0.4), 0.0)
	var aim := flat + viewer * depth
	return aim.normalized() * long if aim.length() > 0.001 else from


## The shortest turn from one direction to the other.
static func _swing(to: Vector3, from: Vector3) -> Basis:
	var a := from.normalized()
	var b := to.normalized()
	var axis := a.cross(b)
	if axis.length() < 0.00001:
		return Basis.IDENTITY
	return Basis(axis.normalized(), a.angle_to(b))


## How far the chest is turned on the hips.
func _twist() -> float:
	return (_swing(chest.y, Vector3.UP).inverse() * chest.z).signed_angle_to(Vector3.BACK, Vector3.DOWN)


## Turns the head to look this way.
func _look(way: Vector3) -> void:
	var here := chest.inverse() * way.normalized()
	here.z = maxf(here.z, 0.15)
	here = here.normalized()
	_set_head(Vector3(-asin(here.y), atan2(here.x, here.z), _head_angles().z))


## Points the top of the head this way.
func _tilt_head(way: Vector3) -> void:
	var angles := _head_angles()
	var here := (chest * Basis(Vector3.UP, angles.y)).inverse() * way.normalized()
	here.y = maxf(here.y, 0.15)
	here = here.normalized()
	_set_head(Vector3(atan2(here.z, here.y), angles.y, -asin(here.x)))


func _head_angles() -> Vector3:
	return (chest.inverse() * head).orthonormalized().get_euler(EULER_ORDER_YXZ)


func _set_head(angles: Vector3) -> void:
	head = (chest * Basis.from_euler(angles.clamp(-HEAD_TURNS, HEAD_TURNS), EULER_ORDER_YXZ)).orthonormalized()


## Leans the chest this way and turns it on the hips, as far as pinned hands and elbows
## allow. Head and arms go along.
func _turn_chest(way: Vector3, twist: float, before: PoseBody) -> void:
	way.y = maxf(way.y, 0.1)
	way = way.normalized()
	var level := Vector2(way.z, way.x)
	if level.length() > 0.0001:
		level = level.normalized()
		var most := 1.0 / Vector2(level.x / (LEANS.x if level.x > 0.0 else LEANS.y), level.y / LEANS.z).length()
		var lean := minf(Vector3.UP.angle_to(way), most)
		way = Vector3(level.y * sin(lean), cos(lean), level.x * sin(lean))
	twist = clampf(twist, -MOST_TWISTED, MOST_TWISTED)
	var twist_before := before._twist()
	var turned := func(share: float) -> bool:
		chest = (_swing(before.chest.y.slerp(way, share), Vector3.UP)
			* Basis(Vector3.UP, lerpf(twist_before, twist, share))).orthonormalized()
		return _loosest(before, [Limb.R_ARM, Limb.L_ARM]) < SLACK
	_as_far_as_possible(turned)
	var done := chest * before.chest.inverse()
	head = (done * before.head).orthonormalized()
	for limb: int in 2:
		if not _hold(limb, before):
			middles[limb] = neck() + done * (before.middles[limb] - before.neck())
			ends[limb] = neck() + done * (before.ends[limb] - before.neck())
			_keep_above_floor(limb)


## Calls `moved` with shares of the way, and leaves it at the largest that it allows.
static func _as_far_as_possible(moved: Callable) -> void:
	if moved.call(1.0):
		return
	var good := 0.0
	var step := 0.5
	while step > 0.002:
		if moved.call(good + step):
			good += step
		step *= 0.5
	moved.call(good)


## How far the pinned places of these limbs are out of reach.
func _loosest(before: PoseBody, limbs: Array) -> float:
	var worst := 0.0
	for limb: int in limbs:
		if _is_middle_pinned(limb):
			worst = maxf(worst, absf(root(limb).distance_to(before.middles[limb]) - UPPER[limb]))
		elif _is_held(limb, before):
			var far := root(limb).distance_to(before.ends[limb])
			worst = maxf(worst, maxf(far - (UPPER[limb] + LOWER[limb]) * LONGEST, _shortest(limb) - far))
	return worst


## Pinned, or a foot that stands on the floor.
func _is_held(limb: int, before: PoseBody) -> bool:
	return _is_end_pinned(limb) or limb >= 2 and before.ends[limb].y < STANDS


## Keeps a pinned limb where it was while the body moves. False when it is free.
func _hold(limb: int, before: PoseBody) -> bool:
	if _is_middle_pinned(limb):
		var lower := before.ends[limb] - before.middles[limb]
		middles[limb] = root(limb) + (before.middles[limb] - root(limb)).normalized() * UPPER[limb]
		_point_lower(limb, lower)
		return true
	if _is_held(limb, before):
		_reach(limb, before.ends[limb], before._bend_of(limb, before.ends[limb]))
		return true
	return false


## Feet that stand on the floor stay there, and so does what is pinned. Everything else
## goes along.
func _move_hips(to: Vector3, before: PoseBody) -> void:
	var moved := func(share: float) -> bool:
		hips = before.hips.lerp(to, share)
		for _i: int in 24:
			hips.y = maxf(hips.y, LOWEST_HIPS)
			for limb: int in 4:
				_pull_hips(limb, before)
		return _loosest(before, [0, 1, 2, 3]) < SLACK
	_as_far_as_possible(moved)
	var step := hips - before.hips
	for limb: int in 4:
		if not _hold(limb, before):
			middles[limb] += step
			ends[limb] += step
			_keep_above_floor(limb)


## Brings the hips back to where this limb reaches its pinned place.
func _pull_hips(limb: int, before: PoseBody) -> void:
	if _is_middle_pinned(limb):
		var way := root(limb) - before.middles[limb]
		hips += way.normalized() * (UPPER[limb] - way.length())
	elif _is_held(limb, before):
		var way := root(limb) - before.ends[limb]
		var longest := (UPPER[limb] + LOWER[limb]) * LONGEST
		if way.length() > longest:
			hips += way.normalized() * (longest - way.length())
		elif way.length() < _shortest(limb):
			hips.y += sqrt(_shortest(limb) ** 2 - Vector2(way.x, way.z).length_squared()) - way.y


## Turns the elbow or knee around the line from shoulder to hand, which both stay.
## Of all places there it takes the one that looks nearest to `to`.
func _swivel(limb: int, to: Vector3, viewer: Vector3) -> void:
	var from := middles[limb]
	var end := ends[limb]
	var way := (end - root(limb)).normalized()
	var bend := (from - root(limb)).slide(way)
	if bend.length() < 0.01:
		return
	var foot := from - bend
	var cost := func(turn: float) -> float:
		var place := foot + bend.rotated(way, turn)
		var off := place - to
		return off.slide(viewer.normalized()).length_squared() + 0.03 * place.distance_squared_to(from) \
			if viewer.length() > 0.1 else off.length_squared()
	var best := 0.0
	var step := TAU / 36.0
	for i: int in range(-17, 19):
		if cost.call(i * step) < cost.call(best):
			best = i * step
	while step > 0.002:
		step *= 0.5
		for turn: float in [best - step, best + step]:
			if cost.call(turn) < cost.call(best):
				best = turn
	_reach(limb, end, bend.rotated(way, best))


static func _shortest(limb: int) -> float:
	return sqrt(UPPER[limb] * UPPER[limb] + LOWER[limb] * LOWER[limb] + 2.0 * UPPER[limb] * LOWER[limb] * cos(MOST_BENT))


## The side to which the elbow or knee points now, carried along to where the hand or foot goes.
func _bend_of(limb: int, to: Vector3) -> Vector3:
	var way := ends[limb] - root(limb)
	var bend := (middles[limb] - root(limb)).slide(way.normalized())
	if bend.length() < 0.03:
		return Vector3.ZERO # Nearly straight: this says nothing.
	return _swing(to - root(limb), way) * bend


## Puts a hand or foot there, or as near as it can come. `bend` is the side to which the
## elbow or knee should point, or zero.
func _reach(limb: int, to: Vector3, bend: Vector3) -> void:
	var from := root(limb)
	var way := to - from
	if way.length() < 0.001:
		way = Vector3.DOWN * 0.001
	var far := clampf(way.length(), _shortest(limb), (UPPER[limb] + LOWER[limb]) * LONGEST)
	way = way.normalized()
	var natural := _natural(limb).slide(way)
	# Where the limb itself points to its natural side, that side says little.
	var counts := smoothstep(0.1, 0.5, natural.length())
	natural = natural.normalized() if natural.length() > 0.0001 else way.cross(Vector3.RIGHT).normalized()
	bend = bend.slide(way).normalized() if bend.length() > 0.001 else natural
	var off := natural.signed_angle_to(bend, way)
	var limit := lerpf(PI, SIDE_LIMIT[limb / 2], counts)
	if absf(off) > limit:
		# Farther off it comes back, so that it does not flip from one limit to the other.
		bend = natural.rotated(way, signf(off) * limit * (PI - absf(off)) / (PI - limit))
	var along := (UPPER[limb] * UPPER[limb] + far * far - LOWER[limb] * LOWER[limb]) / (2.0 * far)
	var middle := way * along + bend * sqrt(maxf(UPPER[limb] * UPPER[limb] - along * along, 0.0))
	middles[limb] = from + _swung(limb, middle.normalized()) * UPPER[limb]
	_point_lower(limb, from + way * far - middles[limb])


## Turns the upper arm or thigh. The forearm or shin hangs as it did.
func _point_upper(limb: int, to: Vector3) -> void:
	var lower := ends[limb] - middles[limb]
	var aim := _swung(limb, to.normalized())
	if limb >= 2:
		# A knee stops at the floor.
		var lowest := (LOWEST_KNEE - root(limb).y) / UPPER[limb]
		if aim.y < lowest:
			var level := Vector3(aim.x, 0.0, aim.z + 0.001).normalized()
			lowest = minf(lowest, 0.95)
			aim = level * sqrt(1.0 - lowest * lowest) + Vector3.UP * lowest
	middles[limb] = root(limb) + aim * UPPER[limb]
	_point_lower(limb, lower)


## Points the forearm or shin that way, as far as an elbow or knee bends like that.
func _point_lower(limb: int, to: Vector3) -> void:
	var upper := (middles[limb] - root(limb)).normalized()
	var aim := _hinged(limb, upper, to.normalized() if to.length() > 0.0001 else upper)
	var lowest := minf((_lowest(limb) - middles[limb].y) / LOWER[limb], 1.0)
	if aim.y < lowest - 0.0001:
		aim = _above_floor(limb, upper, aim, lowest)
	ends[limb] = middles[limb] + aim * LOWER[limb]


## The direction nearest to this one that the elbow or knee allows.
func _hinged(limb: int, upper: Vector3, aim: Vector3) -> Vector3:
	var natural := -_natural(limb).slide(upper)
	var inward := aim.slide(upper) + natural * 0.0001
	if inward.length() < 0.000001:
		return aim
	inward = inward.normalized()
	var counts := smoothstep(0.1, 0.4, natural.length())
	var off := natural.angle_to(inward) if natural.length() > 0.0001 else 0.0
	var bent := upper.angle_to(aim) * (1.0 - counts * smoothstep(FADE_FROM[limb / 2], FADE_TO[limb / 2], off))
	bent = minf(bent, MOST_BENT)
	return (upper * cos(bent) + inward * sin(bent)).normalized()


## A direction that rises by `y`, so that a hand or foot lies on the floor. Of all those
## the elbow or knee allows, the one nearest to `aim`.
func _above_floor(limb: int, upper: Vector3, aim: Vector3, y: float) -> Vector3:
	var level := sqrt(maxf(1.0 - y * y, 0.0))
	var cost := func(turn: float) -> float:
		var way := Vector3(sin(turn) * level, y, cos(turn) * level)
		return way.angle_to(aim) + 6.0 * way.angle_to(_hinged(limb, upper, way))
	var best := 0.0
	var step := TAU / 24.0
	for i: int in 24:
		if cost.call(i * step) < cost.call(best):
			best = i * step
	while step > 0.002:
		step *= 0.5
		for turn: float in [best - step, best + step]:
			if cost.call(turn) < cost.call(best):
				best = turn
	return Vector3(sin(best) * level, y, cos(best) * level)


func _keep_above_floor(limb: int) -> void:
	if ends[limb].y < _lowest(limb):
		_point_lower(limb, ends[limb] - middles[limb])


## This direction of an upper arm or thigh, brought back to where a joint can turn it.
func _swung(limb: int, aim: Vector3) -> Vector3:
	var on := chest if limb < 2 else Basis.IDENTITY
	var side := _side(limb)
	var here := on.inverse() * aim
	here = _at_most(here, Vector3.FORWARD, MOST_BACK[limb / 2])
	here = _at_most(here, Vector3.LEFT * side, MOST_IN[limb / 2])
	here = _at_most(here, Vector3.UP, MOST_UP[limb / 2])
	return on * here


## Goes at most this far in that direction; what is too much goes downwards.
static func _at_most(aim: Vector3, way: Vector3, most: float) -> Vector3:
	var far := aim.dot(way)
	if far <= most:
		return aim
	var rest := aim - way * far
	rest += (Vector3.DOWN.slide(way) + Vector3.BACK.slide(way) * 0.5) * (far - most) * 0.5
	return way * most + rest.normalized() * sqrt(1.0 - most * most)