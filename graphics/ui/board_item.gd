extends Node2D
## Something on a layer that can be chosen, moved and copied: a stroke, a text, a
## shape or an arrow.
##
## An item on the board is never changed. Moving, recolouring or editing puts a new
## one in its place, so the old one can go into Undo as it is.

const BoardItem = preload("board_item.gd")

## No connection point.
const NOWHERE: Vector2 = Vector2(-1.0, -1.0)

static var _ids: int = 0

## Stays the same when the item is replaced by a changed one, so arrows find it again.
var id: int = 0
var color: Color = Color.WHITE:
	set(value):
		color = value
		_update_look()
## How far it is turned around its middle. Its other properties say how it lies upright.
var angle: float = 0.0:
	set(value):
		angle = 0.0 if absf(wrapf(value, -PI, PI)) < 0.0001 else wrapf(value, -PI, PI)
		preview(Transform2D.IDENTITY)
## Set by the layer when it cannot fade as a whole.
var fade: float = 1.0:
	set(value):
		if value != fade:
			fade = value
			_update_look()


func _init() -> void:
	_ids += 1
	id = _ids


func _enter_tree() -> void:
	preview(Transform2D.IDENTITY)


## What to call it on the screen.
func kind() -> String:
	return ""


## Is it part of what is drawn, and not only a help on the screen?
func is_ink() -> bool:
	return true


## What it covers while it lies upright.
func upright_box() -> Rect2:
	return Rect2()


## The area it covers, on its layer.
func covers() -> Rect2:
	return upright_box() if angle == 0.0 else turn() * upright_box()


## Turns it from upright to how it lies on its layer.
func turn() -> Transform2D:
	return turn_around(upright_box().get_center(), angle) if angle != 0.0 else Transform2D.IDENTITY


static func turn_around(middle: Vector2, by: float) -> Transform2D:
	return Transform2D(by, middle - middle.rotated(by))


## This place on its layer, seen as if the item lay upright.
func when_upright(place: Vector2) -> Vector2:
	return turn().affine_inverse() * place if angle != 0.0 else place


## A box after a change, but still upright; it then has to be turned around its middle
## by the rotation of that change.
static func changed_box(change: Transform2D, box: Rect2) -> Rect2:
	var size := box.size * change.get_scale().x
	return Rect2(change * box.get_center() - size * 0.5, size)


## Is it within `reach` of this place on its layer?
func is_at(_place: Vector2, _reach: float) -> bool:
	return false


## Is this place in its empty middle?
func surrounds(_place: Vector2) -> bool:
	return false


## The same item moved or resized on its layer, and `alpha` times as strong.
func copy(_change: Transform2D, _alpha: float) -> BoardItem:
	return null


## The same item, still under its id, with these properties changed.
func with(changes: Dictionary) -> BoardItem:
	var other := copy(Transform2D.IDENTITY, 1.0)
	other.id = id
	for property: String in changes:
		other.set(property, changes[property])
	return other


## Shows a move or resize that is not done yet.
func preview(change: Transform2D) -> void:
	transform = change * turn()


## Would a round eraser on its way between two places come near?
func is_near(from: Vector2, to: Vector2, radius: float) -> bool:
	return Rect2(from, Vector2.ZERO).expand(to).grow(radius).intersects(covers(), true)


## Would that eraser touch it? Only asked when it comes near.
func is_touched_by(from: Vector2, to: Vector2, radius: float) -> bool:
	return Rect2(when_upright(from), Vector2.ZERO).expand(when_upright(to)).grow(radius).intersects(upright_box(), true)


## Where an arrow from outside to its middle ends, while it lies upright in this box.
func edge_toward(box: Rect2, outside: Vector2) -> Vector2:
	var way := outside - box.get_center()
	var share := maxf(absf(way.x) / maxf(box.size.x * 0.5, 0.001), absf(way.y) / maxf(box.size.y * 0.5, 0.001))
	return box.get_center() + way / maxf(share, 1.0)


## Its connection points, as shares of the width and height of its upright box.
func spots() -> PackedVector2Array:
	return [Vector2(1.0, 0.5), Vector2(0.5, 1.0), Vector2(0.0, 0.5), Vector2(0.5, 0.0)]


func place_of(spot: Vector2, box: Rect2) -> Vector2:
	return box.position + spot * box.size


## Where this connection point is on its layer.
func spot_place(spot: Vector2) -> Vector2:
	return turn() * place_of(spot, upright_box())


## The connection point within `reach` of this place on its layer, or NOWHERE.
func spot_at(place: Vector2, reach: float) -> Vector2:
	var found := NOWHERE
	for spot: Vector2 in spots():
		var far := spot_place(spot).distance_to(place)
		if far < reach:
			reach = far
			found = spot
	return found


## The way a line leaves from this point: straight out of the nearest side.
func way_from(spot: Vector2) -> Vector2:
	var out := spot - Vector2.ONE * 0.5
	return Vector2(signf(out.x), 0.0) if absf(out.x) >= absf(out.y) else Vector2(0.0, signf(out.y))


## The middle of the side that looks at this place.
func side_toward(box: Rect2, outside: Vector2, only_sideways: bool) -> Vector2:
	var way := (outside - box.get_center()) / box.size.max(Vector2.ONE * 0.001)
	if only_sideways or absf(way.x) >= absf(way.y):
		return Vector2(1.0 if way.x >= 0.0 else 0.0, 0.5)
	return Vector2(0.5, 1.0 if way.y >= 0.0 else 0.0)


## Fades as one picture, or the overlaps inside it would show.
func _update_look() -> void:
	modulate = Color(color, 1.0)
	if _draws_with_children():
		_fade_as_one(self, color.a * fade)
	else:
		self_modulate.a = color.a * fade


## Is everything one sees of it drawn by nodes or canvas items below it? Only those can
## fade as one: of what a group itself draws, Godot only uses the shape.
func _draws_with_children() -> bool:
	return false


static func _fade_as_one(what: Node2D, alpha: float) -> void:
	what.self_modulate.a = alpha
	RenderingServer.canvas_item_set_canvas_group_mode(what.get_canvas_item(),
		RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT if alpha < 1.0
		else RenderingServer.CANVAS_GROUP_MODE_DISABLED, 5.0, true, 5.0)
