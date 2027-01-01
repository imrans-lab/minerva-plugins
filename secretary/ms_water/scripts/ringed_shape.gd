extends RefCounted
## The shape of a garment as it was built: a stack of rings, one above another, each an ellipse
## round an upright axis, carried by a bone.
##
## A ring is a Vector4: x its height, y half its width, z half its depth, w how far forward its
## centre is. Angles round a ring are measured from her front toward her left. `moved` is where the
## bone that carries the garment is now compared with its rest pose; points are tested where they
## would be if that bone had not moved.

## Top ring first.
var rings: Array[Vector4]
var moved: Transform3D = Transform3D.IDENTITY:
	set(value):
		moved = value
		_moved_back = value.affine_inverse()
var _moved_back: Transform3D = Transform3D.IDENTITY
## For a garment on a body that bends: where each band of it is now compared with its rest pose.
## Band 0 is everything below band_starts[0], and band i + 1 runs up from band_starts[i] to the next
## start (the last to the top). With no bands the whole garment is carried by `moved`.
var band_starts: PackedFloat32Array = []
var band_moved: Array[Transform3D] = []
## The inverse of each of band_moved, made once each time the bands are placed (bands_placed).
var _band_back: Array[Transform3D] = []
## A garment thrown outward (a spinning skirt) stands further out the lower down it is: the shape
## to stay out of grows by twice this for each unit of height below `flares_below`.
var flare: float = 0.0
var flares_below: float = 0.0


func _init(p_rings: Array[Vector4], p_flares_below: float) -> void:
	rings = p_rings
	flares_below = p_flares_below


## The ring at a height, between the two built rings nearest it.
func ring_at(height: float) -> Vector4:
	var place: float = clampf((rings[0].x - height) / (rings[0].x - rings[-1].x), 0.0, 1.0) * float(rings.size() - 1)
	var below: int = mini(int(place), rings.size() - 2)
	return rings[below].lerp(rings[below + 1], place - float(below))


## The point of a ring at an angle, `off` further out than the cloth.
static func point_on(ring: Vector4, angle: float, off: float) -> Vector3:
	return Vector3(sin(angle) * (ring.y + off), ring.x, ring.w + cos(angle) * (ring.z + off))


## The corners of the solid slice between two rings, `off` larger than the cloth all round, with
## `sides` corners to each ring.
static func slice_corners(top: Vector4, bottom: Vector4, sides: int, off: float) -> PackedVector3Array:
	var corners: PackedVector3Array = []
	for ring: Vector4 in [top, bottom]:
		for step: int in sides:
			corners.append(point_on(ring, TAU * float(step) / float(sides), off))
	return corners


## Call after setting band_moved, before pushing points out.
func bands_placed() -> void:
	_band_back.resize(band_moved.size())
	for band: int in band_moved.size():
		_band_back[band] = band_moved[band].affine_inverse()


## Moves a point that is inside the garment, or closer to it than `margin`, straight out to that distance.
## With bands, each band whose own place has the point inside its heights pushes it out in turn: where
## a body bends, two bands overlap on the inside of the bend and both keep it out. On the outside of a
## bend they open apart, and a point in the wedge between falls in neither: it is pushed out of both
## bands beside it, the one it is above and the one it is below.
func push_out(moved_point: Vector3, margin: float) -> Vector3:
	if band_moved.is_empty():
		return _push_out_of(moved_point, margin, moved, _moved_back)
	assert(_band_back.size() == band_moved.size(), "bands_placed() was not called after the bands were placed")
	var in_none: bool = true
	var above: int = -1
	for band: int in band_moved.size():
		var height: float = (_band_back[band] * moved_point).y
		var over_bottom: bool = band == 0 or height >= band_starts[band - 1]
		var under_top: bool = band == band_starts.size() or height < band_starts[band]
		if over_bottom and under_top:
			in_none = false
			moved_point = _push_out_of(moved_point, margin, band_moved[band], _band_back[band])
		elif not under_top:
			above = band
	if in_none and above >= 0 and above + 1 < band_moved.size():
		var below_next: float = (_band_back[above + 1] * moved_point).y
		if below_next < band_starts[above]:
			moved_point = _push_out_of(moved_point, margin, band_moved[above], _band_back[above])
			moved_point = _push_out_of(moved_point, margin, band_moved[above + 1], _band_back[above + 1])
	return moved_point


## push_out, for the garment carried by `carried`.
func _push_out_of(moved_point: Vector3, margin: float, carried: Transform3D, back: Transform3D) -> Vector3:
	var point: Vector3 = back * moved_point
	if point.y > rings[0].x or point.y < rings[-1].x:
		return moved_point
	var ring: Vector4 = ring_at(point.y)
	var offset: Vector2 = Vector2(point.x, point.z - ring.w)
	margin += 2.0 * flare * maxf(flares_below - point.y, 0.0)
	var inside: float = _share_of_way_out(offset, ring, margin)
	if inside >= 1.0:
		return moved_point
	if inside < 1.0:
		offset = offset / inside if inside > 1e-4 else Vector2(0.0, -(ring.z + margin))
		point.x = offset.x
		point.z = offset.y + ring.w
	return carried * point


## Whether a point, given where it was built, was built inside the garment or closer to it than `margin`.
func built_inside(point: Vector3, margin: float) -> bool:
	if point.y > rings[0].x or point.y < rings[-1].x:
		return false
	var ring: Vector4 = ring_at(point.y)
	return _share_of_way_out(Vector2(point.x, point.z - ring.w), ring, margin) < 1.0


## How far from a ring's middle `offset` reaches, as a share of the way out to the ring made larger
## by `margin`: under 1 is inside it.
static func _share_of_way_out(offset: Vector2, ring: Vector4, margin: float) -> float:
	return (offset / Vector2(ring.y + margin, ring.z + margin)).length()
