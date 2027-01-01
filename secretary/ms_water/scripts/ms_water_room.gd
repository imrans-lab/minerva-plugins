extends RefCounted
## The things that stand in the room with her, as boxes, for her soft parts (tail, skirt, sleeves, sash
## ends) to be kept out of, as MsWaterKeepOuts keeps them out of her body. Each piece of furniture puts
## its boxes in under its own name (the blackboard puts in its frame, panel, shelf, posts and feet), so
## a later piece is one more call to put(). No nodes: the boxes are plain values.


## One box: its middle and axes as a transform, and half its size along each axis.
class Box:
	var name: String
	var place: Transform3D
	var half: Vector3
	## The room seen from the box (place's inverse), kept since every chain point asks for it every step.
	var _from_room: Transform3D

	func _init(p_name: String, p_place: Transform3D, p_half: Vector3) -> void:
		name = p_name
		place = p_place
		half = p_half
		_from_room = p_place.affine_inverse()

	## Conservative room-space bounds. Padding accounts for margin along the box's own axes,
	## including rotated/scaled boxes; exact contact still uses the oriented box below.
	func bounds() -> AABB:
		var extent: Vector3 = place.basis.x.abs() * half.x + place.basis.y.abs() * half.y + place.basis.z.abs() * half.z
		return AABB(place.origin - extent, extent * 2.0)

	func margin_scale() -> float:
		var padding: Vector3 = place.basis.x.abs() + place.basis.y.abs() + place.basis.z.abs()
		return maxf(padding.x, maxf(padding.y, padding.z))

	## The box from its lowest to its highest corner, in the space `space` maps it into.
	static func between(p_name: String, low: Vector3, high: Vector3, space: Transform3D = Transform3D.IDENTITY) -> Box:
		return Box.new(p_name, space * Transform3D(Basis.IDENTITY, (low + high) * 0.5), (high - low).abs() * 0.5)

	## How far inside the box, grown by `margin`, `point` is: above 0 inside, the distance to its nearest face.
	func depth(point: Vector3, margin: float = 0.0) -> float:
		var local: Vector3 = _from_room * point
		var room: Vector3 = half + Vector3.ONE * margin - local.abs()
		return minf(room.x, minf(room.y, room.z))

	## How far `point` is from the box seen from above (its height left out; the box stands upright, as
	## furniture does): 0 when the point is over or under it.
	func gap_across_floor(point: Vector3) -> float:
		var local: Vector3 = _from_room * point
		return Vector2(maxf(absf(local.x) - half.x, 0.0), maxf(absf(local.z) - half.z, 0.0)).length()

	## The heights the box spans (it stands upright), lowest and highest.
	func heights() -> Vector2:
		return Vector2(place.origin.y - half.y, place.origin.y + half.y)

	## `point` moved out of the box grown by `margin`, the shortest way, onto its surface; as it is when outside.
	## Called every physics step on a chain whose points move a little at a time, so a point is caught
	## at the edge as it comes in and slides along the face, never deep enough to be pushed out the far side.
	func push_out(point: Vector3, margin: float) -> Vector3:
		var local: Vector3 = _from_room * point
		var grown: Vector3 = half + Vector3.ONE * margin
		var room: Vector3 = grown - local.abs()
		if room.x <= 0.0 or room.y <= 0.0 or room.z <= 0.0:
			return point
		var axis: int = 0 if room.x <= room.y and room.x <= room.z else (1 if room.y <= room.z else 2)
		local[axis] = grown[axis] * (1.0 if local[axis] >= 0.0 else -1.0)
		return place * local


## Every box in the room, by the name of what put it there.
var _things: Dictionary[String, Array] = {}


## Puts a thing's boxes in the room (in the room's space), in place of any it had; an empty list takes it out.
func put(thing: String, placed: Array[Box]) -> void:
	if placed.is_empty():
		_things.erase(thing)
	else:
		_things[thing] = placed


## Every box, in the room's space.
func boxes() -> Array[Box]:
	var all: Array[Box] = []
	for thing: String in _things:
		for box: Box in _things[thing]:
			all.append(box)
	return all


## Every box as seen from a space placed at `space` in the room (her skeleton's), for keeping her
## parts out of them in her skeleton's own space.
func boxes_in(space: Transform3D) -> Array[Box]:
	var into: Transform3D = space.affine_inverse()
	var seen: Array[Box] = []
	for box: Box in boxes():
		seen.append(Box.new(box.name, into * box.place, box.half))
	return seen


## `point` moved out of each of `boxes`, grown by `margin`, in turn.
static func push_out_of(boxes_seen: Array[Box], point: Vector3, margin: float) -> Vector3:
	for box: Box in boxes_seen:
		point = box.push_out(point, margin)
	return point
