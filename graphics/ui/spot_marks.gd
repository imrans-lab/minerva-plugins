extends Node2D
## Shows a shape's connection points, as Visio does while one draws a connector.

const BoardItem = preload("board_item.gd")
const LayerOutline = preload("layer_outline.gd")
const SpotMarks = preload("spot_marks.gd")

const RADIUS: float = 4.5

var _places: Array[Vector2] = []
var _lit: int = -1


## `spot` is the one that would be taken, or BoardItem.NOWHERE.
func show_for(item: BoardItem, spot: Vector2) -> void:
	var to_screen := item.get_global_transform_with_canvas()
	var spots := item.spots()
	_places.clear()
	for one: Vector2 in spots:
		_places.append(to_screen * item.place_of(one, item.upright_box()))
	_lit = spots.find(spot)
	visible = true
	queue_redraw()


func _draw() -> void:
	for i: int in _places.size():
		var is_lit := i == _lit
		draw_circle(_places[i], RADIUS * (2.0 if is_lit else 1.0) + 1.5, Color.WHITE)
		draw_circle(_places[i], RADIUS * (2.0 if is_lit else 1.0), LayerOutline.CHOSEN)
