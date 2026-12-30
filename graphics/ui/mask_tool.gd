extends Node2D
## Brush, box and lasso that say which part of a picture AI may change. That part belongs
## to the picture, see `BoardPicture.mask`, and is shown in red. The eraser end of the pen,
## or Alt, takes away from it.

const BoardArea = preload("board_area.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const MaskTool = preload("mask_tool.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")

## This picture has another mask now, or none.
signal mask_changed(picture: BoardPicture)
signal missed

enum Way { BRUSH, BOX, LASSO }

const RED: Color = Color(1.0, 0.13, 0.2, 0.5)
const DRAG_STARTS: float = 4.0
## Pixels of a new mask along its longer side. The change gets a soft edge that is wider
## than one of them, and Undo keeps a mask for each stroke.
const LONGEST: float = 768.0

## How wide the brush is on the screen.
var brush: float = 40.0
## Is a mask tool in use? It shows all masks; otherwise only the one the AI panel uses.
var is_in_use: bool = false
## Is it the brush that is in use? Then a ring shows how wide it is.
var shows_brush: bool = false:
	set(value):
		shows_brush = value
		_pen = Vector2.INF
## Gives the picture whose mask the AI panel uses, or null.
var in_panel: Callable = func() -> BoardPicture: return null

var _board: PenBoard = null
var _way: Way = Way.BRUSH
var _takes_away: bool = false
var _is_dragging: bool = false
## The line of the drag, and where the pen is, on the screen.
var _line: PackedVector2Array = PackedVector2Array()
var _pen: Vector2 = Vector2.INF
## While the brush paints: the picture, its mask so far, and how that looks.
var _picture: BoardPicture = null
var _work: Image = null
var _look: ImageTexture = null
var _is_look_old: bool = false
## The id of the picture that was masked last.
var _newest: int = 0


func use_board(board: PenBoard) -> void:
	_board = board


func is_busy() -> bool:
	return _is_dragging


func use(way: Way, mouse: InputEventMouse, button: InputEventMouseButton, is_eraser: bool) -> void:
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	var before := _pen
	_pen = mouse.position
	if is_left and button.pressed:
		_way = way
		_takes_away = is_eraser or mouse.alt_pressed
		_is_dragging = true
		_line = [_pen]
		_picture = null
		before = _pen
	if not _is_dragging:
		return
	match _way:
		Way.BRUSH:
			_paint(before, _pen)
		Way.LASSO:
			_line.append(_pen)
		Way.BOX:
			var from := _line[0]
			_line = [from, Vector2(_pen.x, from.y), _pen, Vector2(from.x, _pen.y)]
	if is_left and not button.pressed:
		_is_dragging = false
		_finish()


## One can begin beside the picture; the first one touched is meant.
func _paint(from: Vector2, to: Vector2) -> void:
	if _picture == null:
		_picture = _picture_at(to)
		if _picture == null:
			return
		_work = _mask_of(_picture)
		_look = ImageTexture.create_from_image(_work)
	var to_mask := _to_mask(_picture, _work)
	BoardArea.fill_way(_work, to_mask * from, to_mask * to, brush * 0.5 * to_mask.get_scale().x,
		Color(0.0, 0.0, 0.0, 0.0) if _takes_away else Color.WHITE)
	_is_look_old = true


func _finish() -> void:
	if _way == Way.BRUSH:
		if _picture == null:
			missed.emit()
		else:
			_give(_picture, _work)
		_picture = null
		_work = null
		_look = null
		return
	var drawn := Rect2(_line[0], Vector2.ZERO)
	for place: Vector2 in _line:
		drawn = drawn.expand(place)
	if drawn.size.length() < DRAG_STARTS:
		return
	var picture := _picture_at(_line[0])
	if picture == null:
		picture = _picture_in(_board.get_global_transform_with_canvas().affine_inverse() * drawn)
	if picture == null:
		missed.emit()
		return
	var work := _mask_of(picture)
	var shape := BoardArea.new(Rect2(Vector2.ZERO, work.get_size()), 1.0)
	shape.fill_inside(_to_mask(picture, work) * _line)
	_join(work, shape.image, _takes_away)
	_give(picture, work)


## Makes a chosen area part of the mask of the picture below it. "" or why not.
func take_area(area: BoardArea) -> String:
	var picture := _picture_in(area.bounds()) if area.sheet == null or not is_instance_valid(area.sheet) or not area.sheet.is_inside_tree() else area.sheet
	if picture == null:
		return "There is no picture in the area. A mask belongs to a picture."
	if picture.angle != 0.0:
		return "Turn the picture upright first, or use the mask tools."
	var work := _mask_of(picture)
	_join(work, area.mask_for(Rect2(picture.box.position + (picture.get_parent() as PenLayer).position, picture.box.size), work.get_size()), false)
	if work.is_invisible():
		return "The area is not on the picture."
	_give(picture, work)
	return ""


## The mask that Clear takes away: the newest, or else the one in front.
func to_clear() -> BoardPicture:
	var newest := _board.find(_newest) as BoardPicture
	if newest != null and newest.mask != null:
		return newest
	for picture: BoardPicture in _pictures():
		if picture.mask != null:
			return picture
	return null


## Of this picture, or else the one that `to_clear` gives.
func clear(picture: BoardPicture = to_clear()) -> void:
	if picture != null and not _is_dragging:
		_put(picture, null)


## The picture a change was made in, when its mask can be used again; or null.
func source_of(change: BoardPicture) -> BoardPicture:
	return _board.find(change.part_of) as BoardPicture if change != null and change.part_of != 0 and change.made_with != null else null


## Puts the mask of an earlier change back on its picture.
func use_again(change: BoardPicture) -> void:
	var picture := source_of(change)
	if picture != null and not _is_dragging:
		_put(picture, change.made_with)


static func _join(work: Image, by: Image, takes_away: bool) -> void:
	var all := Rect2i(Vector2i.ZERO, work.get_size())
	work.blit_rect_mask(BoardArea.empty(all.size) if takes_away else by, by, all, Vector2i.ZERO)


func _give(picture: BoardPicture, work: Image) -> void:
	var before := _mask_of(picture)
	if work.get_data() != before.get_data():
		_put(picture, null if work.is_invisible() else work)


func _put(picture: BoardPicture, mask: Image) -> void:
	var other := picture.with({"mask": mask}) as BoardPicture
	_newest = other.id
	_board.begin_action()
	_board.swap([picture] as Array[BoardItem], [other] as Array[BoardItem])
	_board.end_action()
	mask_changed.emit(other)


## A copy to work on.
func _mask_of(picture: BoardPicture) -> Image:
	if picture.mask != null:
		return picture.mask.duplicate()
	var size := picture.box.size
	return BoardArea.empty(Vector2i((size * LONGEST / maxf(size.x, size.y)).round()).max(Vector2i.ONE))


## From the screen to the pixels of its mask.
static func _to_mask(picture: BoardPicture, mask: Image) -> Transform2D:
	var scale := Vector2(mask.get_size()) / picture.box.size
	return Transform2D(0.0, scale, 0.0, -picture.box.position * scale) * picture.get_global_transform_with_canvas().affine_inverse()


## All that one sees, the front one first. Also on locked layers: a mask changes no picture.
func _pictures() -> Array[BoardPicture]:
	var found: Array[BoardPicture] = []
	for layer: PenLayer in _board.get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			if item is BoardPicture:
				found.push_front(item)
	return found


## An earlier change belongs to the picture that was changed.
func _whole(picture: BoardPicture) -> BoardPicture:
	var source := _board.find(picture.part_of) as BoardPicture if picture.part_of != 0 else null
	return source if source != null and source.is_visible_in_tree() else picture


func _picture_at(on_screen: Vector2) -> BoardPicture:
	var place := _board.get_global_transform_with_canvas().affine_inverse() * on_screen
	for picture: BoardPicture in _pictures():
		if picture.is_at(place - (picture.get_parent() as PenLayer).position, 0.0):
			var whole := _whole(picture)
			if not _takes_away or whole.mask != null:
				return whole
	return null


## The picture that fills most of this part of the board.
func _picture_in(part: Rect2) -> BoardPicture:
	var best: BoardPicture = null
	var most := 0.0
	for picture: BoardPicture in _pictures():
		var box := picture.covers()
		box.position += (picture.get_parent() as PenLayer).position
		var shared := box.intersection(part).get_area()
		if shared > most * 1.001 and _whole(picture) == picture:
			best = picture
			most = shared
	return best


func _process(_delta: float) -> void:
	if _is_look_old and _look != null:
		_look.update(_work)
	_is_look_old = false
	queue_redraw()


func _draw() -> void:
	var those: Array[BoardPicture] = []
	if is_in_use:
		those = _pictures()
	var asked: BoardPicture = in_panel.call()
	if asked != null and asked not in those:
		those.append(asked)
	for picture: BoardPicture in those:
		var look: Texture2D = _look if picture == _picture else picture.mask_texture()
		if look != null:
			draw_set_transform_matrix(picture.get_global_transform_with_canvas())
			draw_texture_rect(look, picture.box, false, RED)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if not is_in_use:
		return
	if _is_dragging and _line.size() > 1:
		var closed := _line.duplicate()
		closed.append(_line[0])
		draw_polyline(closed, Color.BLACK, 4.0)
		draw_polyline(closed, Color(RED, 1.0), 2.0)
	elif shows_brush and _pen.is_finite():
		draw_arc(_pen, brush * 0.5, 0.0, TAU, 48, Color.BLACK, 3.0, true)
		draw_arc(_pen, brush * 0.5, 0.0, TAU, 48, Color.WHITE, 1.5, true)
