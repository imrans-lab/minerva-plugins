extends RefCounted

const MsWaterBodyLayout = preload("ms_water_body_layout.gd")
## The front of a character's chest and collar as it was built, for something that lies on it (a
## necklace) to be kept off: at each of a column of heights, how far forward the middle of her robe
## is, and how far the surface is from that middle at each angle round from straight in front.
##
## `moved` is where the chest bone is now compared with its rest pose; points are tested where they
## would be if her chest had not moved.

var moved: Transform3D = Transform3D.IDENTITY:
	set(value):
		moved = value
		_back = value.affine_inverse()
var _back: Transform3D = Transform3D.IDENTITY
var _layout: MsWaterBodyLayout


func _init(layout: MsWaterBodyLayout) -> void:
	_layout = layout


## How far the surface is from the middle of her robe at one of the built heights (`row`) and angles
## (`column`). Every read of the built table goes through here.
func _built(row: int, column: int) -> float:
	return _layout.chest_surface[row * _layout.chest_angles + column]


## Where a height falls among the built heights: the row above it, plus how far down toward the next.
func _row(height: float) -> float:
	var heights: PackedFloat32Array = _layout.chest_heights
	return clampf((heights[0] - height) / (heights[0] - heights[-1]), 0.0, 1.0) * float(heights.size() - 1)


## How far forward the middle of her robe is at a height, as built.
func centre_z(height: float) -> float:
	var row: float = _row(height)
	var upper: int = mini(int(row), _layout.chest_heights.size() - 2)
	return lerpf(_layout.chest_centre_z[upper], _layout.chest_centre_z[upper + 1], row - float(upper))


## How far her chest and collar reach from the middle of her robe, at a height and in the direction of `offset`.
func reach(height: float, offset: Vector2) -> float:
	var row: float = _row(height)
	var upper: int = mini(int(row), _layout.chest_heights.size() - 2)
	var down: float = row - float(upper)
	# Angles are measured round from straight in front of her.
	var columns: int = _layout.chest_angles
	var column: float = clampf((rad_to_deg(atan2(offset.x, offset.y)) - _layout.chest_first_angle) / _layout.chest_angle_step, 0.0, float(columns - 1))
	var left: int = mini(int(column), columns - 2)
	var across: float = column - float(left)
	return lerpf(lerpf(_built(upper, left), _built(upper, left + 1), across), lerpf(_built(upper + 1, left), _built(upper + 1, left + 1), across), down)


## How far off the surface a point lies as built (a point given where it was built, not where it is now); 0 if it is inside.
func clearance(built_point: Vector3) -> float:
	var offset: Vector2 = Vector2(built_point.x, built_point.z - centre_z(built_point.y))
	return maxf(offset.length() - reach(built_point.y, offset), 0.0)


## Moves a point that is closer to the surface than `margin`, or inside it, straight out to that distance.
func push_out(moved_point: Vector3, margin: float) -> Vector3:
	var point: Vector3 = _back * moved_point
	var middle: float = centre_z(point.y)
	var offset: Vector2 = Vector2(point.x, point.z - middle)
	var least: float = reach(point.y, offset) + margin
	if offset.length() >= least:
		return moved_point
	offset = offset.normalized() * least if offset.length() > 1e-4 else Vector2(0.0, least)
	return moved * Vector3(offset.x, point.y, offset.y + middle)
