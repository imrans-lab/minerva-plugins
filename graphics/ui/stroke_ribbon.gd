extends RefCounted
## Turns a stroke's points and widths into one triangle mesh: a ribbon that is round
## at its ends and at sharp corners.

const StrokeRibbon = preload("stroke_ribbon.gd")

## A corner sharper than this (cosine of about 30 degrees) gets a round joint.
const SHARP: float = 0.87
const ROUND_SIDES: int = 24

var points: PackedVector2Array = PackedVector2Array()
## For each point, the way to it from the stroke's middle line (see stroke.gdshader).
var outward: PackedVector2Array = PackedVector2Array()
var indices: PackedInt32Array = PackedInt32Array()

var _at: PackedVector2Array = PackedVector2Array()
var _widths: PackedFloat32Array = PackedFloat32Array()


## Points closer than half a screen pixel (`unit`) add nothing one could see.
func add(at: Vector2, width: float, unit: float) -> void:
	if not _at.is_empty() and _at[-1].distance_to(at) < unit * 0.5:
		_widths[-1] = maxf(_widths[-1], width)
		return
	_at.append(at)
	_widths.append(width)


func finish() -> void:
	_add_round(0)
	if _at.size() < 2:
		return
	var side := _side(0)
	_add_pair(0, side)
	for i: int in range(1, _at.size() - 1):
		var next := _side(i)
		if side.dot(next) > SHARP:
			_add_pair(i, (side + next).normalized())
			_join_last_pairs()
		else:
			_add_pair(i, side)
			_join_last_pairs()
			_add_round(i)
			_add_pair(i, next)
		side = next
	_add_pair(_at.size() - 1, side)
	_join_last_pairs()
	_add_round(_at.size() - 1)


func _side(i: int) -> Vector2:
	return (_at[i + 1] - _at[i]).normalized().orthogonal()


func _add_pair(i: int, side: Vector2) -> void:
	_add_point(i, side)
	_add_point(i, -side)


func _add_point(i: int, way: Vector2) -> void:
	outward.append(way * _widths[i] * 0.5)
	points.append(_at[i] + outward[-1])


func _join_last_pairs() -> void:
	var n := points.size()
	indices.append_array([n - 4, n - 3, n - 2, n - 3, n - 1, n - 2])


func _add_round(i: int) -> void:
	var first := points.size()
	for k: int in ROUND_SIDES:
		_add_point(i, Vector2.from_angle(k * TAU / ROUND_SIDES))
	for k: int in range(1, ROUND_SIDES - 1):
		indices.append_array([first, first + k, first + k + 1])
