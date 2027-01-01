extends Node2D
## A picture on the board whose sides one drags outwards; what is new gets made by the
## picture generator. It works on what one sees in the picture's place, so that a part
## added before is continued as well.

const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const ExtendFrame = preload("extend_frame.gd")
const PenBoard = preload("board.gd")

const TINT: Color = Color("8f8af5")
const HANDLE: float = 14.0
## Distances on the screen.
const REACH: float = 24.0
const LETTERS: int = 16
## The generator makes no side longer than 2048 pixels; two are left for rounding.
const MOST: float = 2046.0
## Below this its pictures are poor.
const LEAST: float = 1024.0
## It blends so many pixels of the old picture into the new part.
const BAND: int = 24

## The pictures, chosen when it was opened, and what they cover on the board.
var sources: Array[BoardItem] = []
var box: Rect2 = Rect2()
## The same with what is to be added.
var frame: Rect2 = Rect2()

var _board: PenBoard = null
## Which sides are dragged: -1 left or top, 1 right or bottom, 0 none.
var _sides: Vector2i = Vector2i.ZERO
var _from: Vector2 = Vector2.ZERO
var _frame_before: Rect2 = Rect2()
var _to_screen: Transform2D = Transform2D.IDENTITY


func open(board: PenBoard, items: Array[BoardItem], covered: Rect2) -> void:
	_board = board
	sources = items.duplicate()
	box = covered
	frame = covered
	_sides = Vector2i.ZERO
	visible = true
	queue_redraw()


func close() -> void:
	visible = false
	_sides = Vector2i.ZERO


func is_dragging() -> bool:
	return visible and _sides != Vector2i.ZERO


func is_larger() -> bool:
	return not frame.is_equal_approx(box)


func use(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var here := _board.get_global_transform_with_canvas().affine_inverse() * mouse.position
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	if is_left and button.pressed:
		_sides = _sides_at(mouse.position)
		_from = here
		_frame_before = frame
	elif _sides != Vector2i.ZERO:
		_drag(here - _from)
		if is_left:
			_sides = Vector2i.ZERO


func _sides_at(on_screen: Vector2) -> Vector2i:
	var shown := _board.get_global_transform_with_canvas() * frame
	if not shown.grow(REACH).has_point(on_screen):
		return Vector2i.ZERO
	var found := Vector2i.ZERO
	for axis: int in 2:
		var before := absf(on_screen[axis] - shown.position[axis])
		var after := absf(on_screen[axis] - shown.end[axis])
		if minf(before, after) < REACH:
			found[axis] = -1 if before < after else 1
	return found


## No side goes into the picture, or further from it than the picture is long.
func _drag(by: Vector2) -> void:
	var low := _frame_before.position
	var high := _frame_before.end
	for axis: int in 2:
		if _sides[axis] < 0:
			low[axis] = clampf(low[axis] + by[axis], box.position[axis] - box.size[axis], box.position[axis])
		elif _sides[axis] > 0:
			high[axis] = clampf(high[axis] + by[axis], box.end[axis], box.end[axis] + box.size[axis])
	frame = Rect2(low, high - low)
	queue_redraw()


## What the generator gets: the `size` of the old picture in pixels, how many to `add` on
## the left, top, right and bottom, where the result is on the board (`box`), and the
## `hole` in it where the old picture stays as it is.
func plan() -> Dictionary:
	var finest := INF
	for item: BoardItem in sources:
		if item is BoardPicture:
			finest = minf(finest, (item as BoardPicture).unit())
	var longest := maxf(frame.size.x, frame.size.y) / finest
	var density := clampf(1.0, LEAST / longest, MOST / longest) / finest
	var size := Vector2i((box.size * density).round()).max(Vector2i.ONE)
	var before := Vector2i(((box.position - frame.position) * density).round())
	var after := Vector2i(((frame.end - box.end) * density).round())
	var hole := Rect2i(before, size)
	for axis: int in 2:
		var band := mini(BAND, size[axis] / 4)
		if before[axis] > 0:
			hole.position[axis] += band
			hole.size[axis] -= band
		if after[axis] > 0:
			hole.size[axis] -= band
	return {"size": size, "add": [before.x, before.y, after.x, after.y], "hole": hole,
		"whole": before + size + after,
		"box": Rect2(box.position - Vector2(before) / density, Vector2(before + size + after) / density),
		"is_coarser": density * finest < 0.9}


func _process(_delta: float) -> void:
	if not visible:
		return
	if sources.any(func(item: BoardItem) -> bool: return not is_instance_valid(item) or not item.is_inside_tree()):
		close() # Undo or the layers panel took it away.
		return
	var to_screen := _board.get_global_transform_with_canvas()
	if to_screen != _to_screen:
		_to_screen = to_screen
		queue_redraw()


func _draw() -> void:
	if _board == null:
		return
	var inner := _to_screen * box
	var outer := _to_screen * frame
	for part: Rect2 in [Rect2(outer.position, Vector2(outer.size.x, inner.position.y - outer.position.y)),
			Rect2(outer.position.x, inner.end.y, outer.size.x, outer.end.y - inner.end.y),
			Rect2(outer.position.x, inner.position.y, inner.position.x - outer.position.x, inner.size.y),
			Rect2(inner.end.x, inner.position.y, outer.end.x - inner.end.x, inner.size.y)]:
		if part.has_area():
			draw_rect(part, Color(TINT, 0.25))
	draw_rect(inner, Color(TINT, 0.6), false, 1.0)
	draw_rect(outer, TINT, false, 2.0)
	for across: float in [0.0, 0.5, 1.0]:
		for down: float in [0.0, 0.5, 1.0]:
			if across != 0.5 or down != 0.5:
				var handle := Rect2(outer.position + outer.size * Vector2(across, down) - Vector2.ONE * HANDLE * 0.5, Vector2.ONE * HANDLE)
				draw_rect(handle, Color("2b2b2b"))
				draw_rect(handle, TINT, false, 2.0)
	var text := "Drag a side or a corner outwards"
	if is_larger():
		var planned := plan()
		text = "%d × %d pixels%s" % [planned.whole.x, planned.whole.y, ", coarser than the picture" if planned.is_coarser else ""]
	var wide := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTERS).x
	var place := Vector2(outer.get_center().x - wide * 0.5, outer.end.y + HANDLE + LETTERS)
	draw_string_outline(ThemeDB.fallback_font, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTERS, 5, Color(0.0, 0.0, 0.0, 0.7))
	draw_string(ThemeDB.fallback_font, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTERS, Color.WHITE)
