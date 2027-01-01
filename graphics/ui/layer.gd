extends Node2D
## One layer of the board. Its strokes and texts are its children; moving the layer moves them all.

const BoardArrow = preload("board_arrow.gd")
const BoardItem = preload("board_item.gd")
const PenLayer = preload("layer.gd")

## Outline colours, given to new layers in turn, as Illustrator does.
const TINTS: Array[Color] = [
	Color("4f80ff"), Color("ff4f4f"), Color("4fff4f"), Color("ffff4f"),
	Color("ff4fff"), Color("4fffff"), Color("ff9900"), Color("9933ff")]

var title: String = ""
## The arrows among its items, kept here because they are asked for in every frame.
var arrows: Array[BoardArrow] = []
var tint: Color = Color.WHITE
var locked: bool = false
var opacity: float = 1.0:
	set(value):
		opacity = value
		_update_fade()


func _init() -> void:
	child_entered_tree.connect(func(item: Node) -> void:
		if item is BoardArrow and item not in arrows:
			arrows.append(item)
		if opacity < 1.0:
			_update_fade.call_deferred())
	child_exiting_tree.connect(func(item: Node) -> void:
		if item is BoardArrow:
			arrows.erase(item))


## Fades the layer as one picture, so that crossing strokes do not show through.
## Godot cannot nest that, so with see-through strokes each one fades by itself.
func _update_fade() -> void:
	var one_by_one := get_children().any(
		func(item: BoardItem) -> bool: return item.color.a < 1.0)
	for item: BoardItem in get_children():
		item.fade = opacity if one_by_one else 1.0
	self_modulate.a = 1.0 if one_by_one else opacity
	RenderingServer.canvas_item_set_canvas_group_mode(get_canvas_item(),
		RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT if opacity < 1.0 and not one_by_one
		else RenderingServer.CANVAS_GROUP_MODE_DISABLED, 5.0, true, 5.0)


func can_change() -> bool:
	return visible and not locked


## What the strokes cover, on the board.
func area() -> Rect2:
	var all := Rect2()
	for item: BoardItem in get_children():
		all = all.merge(item.covers()) if all.has_area() else item.covers()
	return Rect2(all.position + position, all.size)


## The front item at this place on the board, or null. With `inside` also one that
## has the place in its empty middle.
func item_at(on_board: Vector2, reach: float, inside: bool = false) -> BoardItem:
	for i: int in range(get_child_count() - 1, -1, -1):
		var item := get_child(i) as BoardItem
		if item.is_at(on_board - position, reach) or inside and item.surrounds(on_board - position):
			return item
	return null
