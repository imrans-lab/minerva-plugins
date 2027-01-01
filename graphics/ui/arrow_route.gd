extends RefCounted
## The way of an arrow from one place to another: straight, with right angles as in
## Visio's flowcharts, or as a curve for mind maps.

const ArrowRoute = preload("arrow_route.gd")

enum Kind { STRAIGHT, CORNERS, CURVE }

## How far a line with corners leaves a shape before it turns, in screen pixels.
const STUB: float = 22.0
const CURVE_STEPS: int = 24
const CURVE_PULL: float = 0.45


## `leave` and `enter` point away from what the line begins and ends at.
static func between(kind: Kind, from: Vector2, leave: Vector2, to: Vector2, enter: Vector2, unit: float) -> PackedVector2Array:
	match kind:
		Kind.CORNERS:
			return _corners(from, leave, to, enter, unit)
		Kind.CURVE:
			var pull := from.distance_to(to) * CURVE_PULL
			var way := PackedVector2Array()
			for i: int in CURVE_STEPS + 1:
				way.append(from.bezier_interpolate(from + leave * pull, to + enter * pull, to, float(i) / CURVE_STEPS))
			return way
	return PackedVector2Array([from, to])


static func _corners(from: Vector2, leave: Vector2, to: Vector2, enter: Vector2, unit: float) -> PackedVector2Array:
	# Close together, two full stubs would run past each other.
	var stub := minf(STUB * unit, absf(leave.dot(to - from)) * 0.5) if leave == -enter and leave.dot(to - from) > 0.0 \
		else STUB * unit
	var a := from + leave * stub
	var b := to + enter * stub
	var way := PackedVector2Array([from, a])
	if absf(leave.x) != absf(enter.x):
		# One leaves sideways and the other up or down: one corner is enough, unless it lies behind.
		var corner := Vector2(b.x, a.y) if leave.x != 0.0 else Vector2(a.x, b.y)
		if (corner - a).dot(leave) < 0.0 or (corner - b).dot(enter) < 0.0:
			corner = Vector2(a.x, b.y) if leave.x != 0.0 else Vector2(b.x, a.y)
		way.append(corner)
	elif leave == enter:
		# Both on the same side: go round outside the one further out.
		var far := maxf(a.dot(leave), b.dot(leave))
		way.append(a + leave * (far - a.dot(leave)))
		way.append(b + leave * (far - b.dot(leave)))
	elif (b - a).dot(leave) >= 0.0:
		var middle := (b - a).dot(leave) * 0.5
		way.append(a + leave * middle)
		way.append(b - leave * middle)
	else:
		# They look away from each other: cross over in the middle.
		var across := leave.orthogonal()
		var middle := (b - a).dot(across) * 0.5
		way.append(a + across * middle)
		way.append(b - across * middle)
	way.append(b)
	way.append(to)
	return _without_needless(way)


## Drops places that repeat or lie on a straight run.
static func _without_needless(way: PackedVector2Array) -> PackedVector2Array:
	var left := PackedVector2Array([way[0]])
	for i: int in range(1, way.size()):
		if way[i].is_equal_approx(left[-1]):
			continue
		if left.size() > 1 and (left[-1] - left[-2]).normalized().is_equal_approx((way[i] - left[-1]).normalized()):
			left[-1] = way[i]
		else:
			left.append(way[i])
	if left.size() == 1:
		left.append(way[-1])
	return left
