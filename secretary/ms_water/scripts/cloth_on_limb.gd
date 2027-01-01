extends RefCounted

const MsWaterBones = preload("ms_water_bones.gd")
const MsWaterCloth = preload("ms_water_cloth.gd")
## A tube of simulated cloth round a limb (a sleeve round her arm), and a safety net that puts it back
## on the limb when it has come off.
##
## Everything that keeps the cloth on (tethers, a seam held by single bones, shapes it is kept out of)
## works nearly always; but a reach that bends the limb double can leave the limb outside some of the
## tube's rings, the cloth hanging beside it, and the simulation never brings it back by itself. So
## every CHECK_SECONDS, while the limb is near its rest pose and its angles at shoulder and elbow are
## steady (bent, the measure is ambiguous), each ring is asked whether the limb's line goes once round
## inside it. Rings read off at every check for OFF_GRACE_SECONDS mean the tube has come off: then
## every loose point of the cloth is held for PUT_BACK_SECONDS and carried from where it is to where
## skinning puts it (as the cloth hangs on bones when it is not simulated), and let go again to hang
## and settle. Steady angles do not mean she is standing still: in a twirl or a jump with her arms held
## steady the rings are read too, and only the grace period keeps a passing swing from being corrected.
##
## Held points are carried, not pushed: a point that is pinned has no mass for the solver, so it goes
## where it is put, through the limb's own collision shapes, which is the only way back on.
## soft_body_move_point on a loose point instead would be undone by those very shapes.

## How often the rings are read.
const CHECK_SECONDS: float = 0.25
## How long rings must read off, at every check from the first that finds them off, before the tube is
## put back: four checks in a row. A swing of the cloth can carry a ring off for a moment and back.
const OFF_GRACE_SECONDS: float = 0.75
## A tube that has to be put back again within this long of the last time waits twice as long as the
## last time before it is put back, so one that keeps coming off in a held pose is not corrected over
## and over. After this long with no correction the wait is back to OFF_GRACE_SECONDS.
const AGAIN_WITHIN_SECONDS: float = 20.0
## How long the cloth takes to be carried back to where skinning puts it.
const PUT_BACK_SECONDS: float = 0.4
## The limb is near rest when its upper bone points within this of where it points at rest (as seen
## from the bone it hangs from) and it is bent at its middle joint by no more than this. Her idle
## posture is within it (her elbows bent about 22 degrees, arms 10 degrees in toward her).
const NEAR_REST_DEGREES: float = 30.0
## The limb is steady when neither of those angles has changed by more than this since the last check.
const STILL_DEGREES: float = 2.0

## What it is and where, for the record: as "sleeve" and "her right arm".
var garment: String
var limb: String
## How many times the tube has been put back on.
var put_backs: int = 0
## How long the rings must read off before the next correction (see AGAIN_WITHIN_SECONDS); and how
## long they did before the last one.
var grace: float = OFF_GRACE_SECONDS
var waited: float = 0.0

var _cloth: MsWaterCloth
var _bones: MsWaterBones
var _skeleton: Skeleton3D
## The bone the limb hangs from, then the limb's upper bone, middle bone and end bone.
var _limb_bones: PackedInt32Array
## Every vertex that is on a ring; each ring as indices into that list, in order round it; each
## ring's number as built; and whether it was built round the upper bone (or else the middle bone).
var _ring_vertices: PackedInt32Array = []
var _rings: Array[PackedInt32Array] = []
var _ring_numbers: PackedInt32Array = []
var _on_upper: PackedByteArray = []
## The vertices that are loose (not pinned by the cloth itself), which a correction holds and carries.
var _loose: PackedInt32Array = []

var _since_check: float = 0.0
var _last_angles: Vector2 = Vector2(INF, INF)
## How long the rings have read off, from the first check that found them off; negative while they are on.
var _off_for: float = -1.0
var _since_put_back: float = INF
## While putting back: how far it has got, and where each loose point was when it started.
var _putting_back: bool = false
var _put_back_for: float = 0.0
var _started_at: PackedVector3Array = []


## `part` is the bone-carried part the cloth was made from (its mesh's texture coordinates run v
## along the tube and u round it, one row of vertices to a ring); rings built less than `rings_from`
## of the way along it (inside the garment they are sewn to) are not read. `limb_bones` is the bone
## the limb hangs from and the limb's three bones, in order from it.
func _init(cloth: MsWaterCloth, part: MeshInstance3D, bones: MsWaterBones, limb_bones: PackedInt32Array, rings_from: float, p_garment: String, p_limb: String) -> void:
	_cloth = cloth
	_bones = bones
	_skeleton = bones.skeleton
	_limb_bones = limb_bones
	garment = p_garment
	limb = p_limb
	var arrays: Array = part.mesh.surface_get_arrays(0)
	var built: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var pinned: PackedInt32Array = cloth.pinned_points()
	for vertex: int in built.size():
		if not pinned.has(vertex):
			_loose.append(vertex)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	_find_rings(uvs, built, rings_from)


## The rings that the limb's line does not go once round, as indices into `rings`: the measure of
## whether the limb is inside the tube. Each ring is a list of indices into `places`, in order round
## it; `places`, `shoulder`, `elbow` and `wrist` (the heads of the limb's three bones) are in one
## space. Each ring is looked at along the bone it was built round, and counted as on when, going once
## round it, it turns once round that bone's line. Only the line's direction matters, not where along it the ring is.
static func rings_off(places: PackedVector3Array, rings: Array[PackedInt32Array], on_upper: PackedByteArray, shoulder: Vector3, elbow: Vector3, wrist: Vector3) -> PackedInt32Array:
	var off: PackedInt32Array = []
	for i: int in rings.size():
		var from: Vector3 = shoulder if on_upper[i] == 1 else elbow
		var axis: Vector3 = ((elbow if on_upper[i] == 1 else wrist) - from).normalized()
		var side_a: Vector3 = axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
		var side_b: Vector3 = axis.cross(side_a)
		var ring: PackedInt32Array = rings[i]
		var turned: float = 0.0
		var before: float = 0.0
		for k: int in ring.size() + 1:
			var from_line: Vector3 = places[ring[k % ring.size()]] - from
			var angle: float = atan2(from_line.dot(side_b), from_line.dot(side_a))
			if k > 0:
				turned += wrapf(angle - before, -PI, PI)
			before = angle
		if absi(roundi(turned / TAU)) != 1:
			off.append(i)
	return off


## The numbers, as built, of the rings the limb is not inside now; empty when it is inside them all.
func off_rings() -> PackedInt32Array:
	var heads: PackedVector3Array = []
	for i: int in range(1, 4):
		heads.append(_skeleton.get_bone_global_pose(_limb_bones[i]).origin)
	var numbers: PackedInt32Array = []
	for i: int in rings_off(_cloth.places_of(_ring_vertices), _rings, _on_upper, heads[0], heads[1], heads[2]):
		numbers.append(_ring_numbers[i])
	return numbers


## Called in every physics step once the cloth's pinned points have been carried for it. Returns the
## numbers of the rings that were off when a correction starts in this step, and is otherwise empty.
func step(delta: float) -> PackedInt32Array:
	if _putting_back:
		_carry_back(delta)
		return []
	_since_put_back += delta
	_since_check += delta
	if _since_check < CHECK_SECONDS:
		return []
	var since: float = _since_check
	_since_check = 0.0
	var angles: Vector2 = _limb_angles()
	var readable: bool = maxf(angles.x, angles.y) <= NEAR_REST_DEGREES and absf(angles.x - _last_angles.x) <= STILL_DEGREES and absf(angles.y - _last_angles.y) <= STILL_DEGREES
	_last_angles = angles
	var off: PackedInt32Array = off_rings() if readable else PackedInt32Array()
	if off.is_empty():
		_off_for = -1.0
		return []
	_off_for = 0.0 if _off_for < 0.0 else _off_for + since
	# Once the last correction is long enough ago, a tube that comes off again waits only the usual grace.
	if _since_put_back > AGAIN_WITHIN_SECONDS:
		grace = OFF_GRACE_SECONDS
	if _off_for < grace - 0.001:
		return []
	waited = grace
	_off_for = -1.0
	_start_putting_back()
	put_backs += 1
	return off


## How far the limb is from rest, in degrees: x how far its upper bone has turned from where it points
## at rest, as seen from the bone it hangs from; y how far it is bent at its middle joint.
func _limb_angles() -> Vector2:
	var heads: PackedVector3Array = []
	var rest: PackedVector3Array = []
	for i: int in range(1, 4):
		heads.append(_skeleton.get_bone_global_pose(_limb_bones[i]).origin)
		rest.append(_bones.rest_origin(_limb_bones[i]))
	var upper: Vector3 = _bones.moved(_limb_bones[0]).basis.inverse() * (heads[1] - heads[0])
	return Vector2(rad_to_deg(upper.angle_to(rest[1] - rest[0])), rad_to_deg((heads[1] - heads[0]).angle_to(heads[2] - heads[1])))


func _start_putting_back() -> void:
	_putting_back = true
	_put_back_for = 0.0
	var body: RID = _cloth.cloth.get_physics_rid()
	_started_at.resize(_loose.size())
	for i: int in _loose.size():
		_started_at[i] = PhysicsServer3D.soft_body_get_point_global_position(body, _loose[i])
		_cloth.cloth.set_point_pinned(_loose[i], true)
	_carry_back(0.0)


## Carries every loose point a step further from where it was toward where skinning puts it now (her
## arm may be breathing), easing in and out; at the end lets them go, and doubles the wait before a
## next correction that comes within AGAIN_WITHIN_SECONDS.
func _carry_back(delta: float) -> void:
	_put_back_for += delta
	var share: float = smoothstep(0.0, PUT_BACK_SECONDS, _put_back_for)
	var skinned: PackedVector3Array = _cloth.skinned_places(_loose)
	var body: RID = _cloth.cloth.get_physics_rid()
	for i: int in _loose.size():
		PhysicsServer3D.soft_body_move_point(body, _loose[i], _started_at[i].lerp(skinned[i], share))
	if _put_back_for >= PUT_BACK_SECONDS:
		for vertex: int in _loose:
			_cloth.cloth.set_point_pinned(vertex, false)
		_putting_back = false
		_last_angles = Vector2(INF, INF)
		grace *= 2.0
		_since_put_back = 0.0


## The rings as rows of the part's vertices with one texture v, each in order of u; a row with more
## than one vertex at some u is two rings built in one place (where the tube starts), and is not read.
## A ring is round the upper bone if its middle, as built, is nearer the upper bone's line than the middle bone's.
func _find_rings(uvs: PackedVector2Array, built: PackedVector3Array, rings_from: float) -> void:
	var rows: Dictionary[int, Dictionary] = {}
	for vertex: int in uvs.size():
		var row: int = roundi(uvs[vertex].y * 1000.0)
		if not rows.has(row):
			rows[row] = {}
		var around: int = roundi(uvs[vertex].x * 10000.0)
		# Two vertices at one place in a row mark it as rings built on top of each other.
		rows[row][around] = -1 if rows[row].has(around) else vertex
	var order: Array = rows.keys()
	order.sort()
	var number: int = 0
	var shoulder: Vector3 = _bones.rest_origin(_limb_bones[1])
	var elbow: Vector3 = _bones.rest_origin(_limb_bones[2])
	var wrist: Vector3 = _bones.rest_origin(_limb_bones[3])
	for row: int in order:
		var ring: Dictionary = rows[row]
		var doubled: bool = ring.values().has(-1)
		number += 2 if doubled else 1
		if doubled or float(row) / 1000.0 < rings_from:
			continue
		var arounds: Array = ring.keys()
		arounds.sort()
		var indices: PackedInt32Array = []
		var middle: Vector3 = Vector3.ZERO
		for around: int in arounds:
			indices.append(_ring_vertices.size())
			var vertex: int = ring[around]
			_ring_vertices.append(vertex)
			middle += built[vertex] / float(arounds.size())
		_rings.append(indices)
		_ring_numbers.append(number - 1)
		var to_upper: float = middle.distance_to(Geometry3D.get_closest_point_to_segment(middle, shoulder, elbow))
		var to_middle: float = middle.distance_to(Geometry3D.get_closest_point_to_segment(middle, elbow, wrist))
		_on_upper.append(1 if to_upper <= to_middle else 0)
