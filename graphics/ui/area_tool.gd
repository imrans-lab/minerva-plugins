extends Node2D
## Magic wand, box and lasso: choose a part of the board, whatever lies there, and cut
## it out, delete it or fill it. It only turns those objects into pictures that the
## edge of the area really cuts.

const AreaTool = preload("area_tool.gd")
const BoardArea = preload("board_area.gd")
const BoardCamera = preload("board_camera.gd")
const BoardArrow = preload("board_arrow.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardShape = preload("board_shape.gd")
const BoardText = preload("board_text.gd")
const LayerOutline = preload("layer_outline.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PenStroke = preload("stroke.gd")

signal area_changed
## What was cut out, to be moved.
signal cut_out(items: Array[BoardItem])
## The wand has chosen a whole thing, not a colour.
signal thing_chosen
## The bucket is done. It did nothing outside of the chosen area; or it came to the edge of
## the view, so there may be a gap in the lines.
signal poured(did_fill: bool, to_the_edge: bool)

enum Way { WAND, BOX, LASSO, BRUSH }

const DRAG_STARTS: float = 4.0
## The wand takes more or less when it slides this far on the screen.
const SLIDE_STARTS: float = 12.0
const SLIDE_DOUBLES: float = 100.0

var area: BoardArea = null
var mode: BoardArea.Mode = BoardArea.Mode.REPLACE
## How wide the area brush is on the screen.
var brush: float = 40.0

## Where a drag of what is in the area has brought it, on the board.
var moved: Transform2D = Transform2D.IDENTITY

var _board: PenBoard = null
var _camera: BoardCamera = null
var _way: Way = Way.BOX
## The line of the drag, on the screen.
var _line: PackedVector2Array = PackedVector2Array()
var _is_dragging: bool = false
var _is_working: bool = false
## While the wand is held down: where it came down, and how far it slid to the right.
var _is_sliding: bool = false
var _slid_from: Vector2 = Vector2.ZERO
var _slide: float = 0.0
## The last thing chosen as a whole. A tap on it takes one colour of it.
var _thing: BoardArea = null
var _mode_now: BoardArea.Mode = BoardArea.Mode.REPLACE
var _shown: Sprite2D = Sprite2D.new()


func use_board(board: PenBoard, camera: BoardCamera) -> void:
	_board = board
	_camera = camera
	_shown.centered = false
	_shown.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shown.material = ShaderMaterial.new()
	_shown.material.shader = preload("area.gdshader")
	_shown.visible = false
	add_child(_shown)


func is_busy() -> bool:
	return _is_dragging or _is_working


func set_area(new_area: BoardArea) -> void:
	if area != null and area != new_area:
		area.forget_texture()
	area = new_area if new_area != null and new_area.bounds().has_area() else null
	_shown.visible = area != null
	_shown.texture = area.texture() if area != null else null
	area_changed.emit()


func _process(_delta: float) -> void:
	if area != null:
		_shown.transform = (_board.get_global_transform_with_canvas() * moved
			* Transform2D(0.0, Vector2.ONE * area.unit(), 0.0, area.box.position))


func use(way: Way, mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	if _is_sliding:
		var slid := mouse.position.x - _slid_from.x
		_slide = slid - clampf(slid, -SLIDE_STARTS, SLIDE_STARTS)
		_is_sliding = mouse.button_mask & MOUSE_BUTTON_MASK_LEFT != 0
	if _is_working:
		return
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	if is_left and button.pressed:
		_way = way
		# The same keys as in the graphics editor v2.
		_mode_now = mode
		if mouse.shift_pressed or mouse.alt_pressed:
			_mode_now = (BoardArea.Mode.INTERSECT if mouse.shift_pressed and mouse.alt_pressed
				else BoardArea.Mode.ADD if mouse.shift_pressed else BoardArea.Mode.SUBTRACT)
		if way == Way.WAND:
			_choose_with_wand(mouse.position)
			return
		if way == Way.BRUSH and _mode_now == BoardArea.Mode.REPLACE:
			_mode_now = BoardArea.Mode.ADD # One paints in many strokes.
		_is_dragging = true
		_line = [mouse.position]
	elif _is_dragging:
		if _way in [Way.LASSO, Way.BRUSH]:
			_line.append(mouse.position)
		else:
			var from := _line[0]
			var to := mouse.position
			_line = [from, Vector2(to.x, from.y), to, Vector2(from.x, to.y)]
		if is_left:
			_is_dragging = false
			_finish_line()
	queue_redraw()


## All of the view, or all of it that is not chosen.
func choose_view(without: BoardArea) -> void:
	var all := _new_area()
	all.image.fill(Color.WHITE)
	set_area(all if without == null else all.joined(without, BoardArea.Mode.SUBTRACT))


func _finish_line() -> void:
	var size := Rect2(_line[0], Vector2.ZERO)
	for place: Vector2 in _line:
		size = size.expand(place)
	var is_tap := size.size.length() < DRAG_STARTS and _way != Way.BRUSH
	var line := _board.get_global_transform_with_canvas().affine_inverse() * _line
	_line.clear()
	if is_tap:
		if _mode_now == BoardArea.Mode.REPLACE:
			set_area(null)
		return
	var chosen := _new_area()
	if _way == Way.BRUSH:
		for i: int in line.size():
			BoardArea.fill_way(chosen.image, (line[maxi(i - 1, 0)] - chosen.box.position) / chosen.unit(),
				(line[i] - chosen.box.position) / chosen.unit(), brush * 0.5, Color.WHITE)
	else:
		chosen.fill_inside(line)
	_join(chosen)


func _join(newer: BoardArea, older: BoardArea = area) -> void:
	if older != null:
		set_area(older.joined(newer, _mode_now))
	elif _mode_now in [BoardArea.Mode.REPLACE, BoardArea.Mode.ADD]:
		set_area(newer)


## On a thing in a picture with plain paper around it, the wand takes the whole thing;
## anywhere else, or on the same thing again, what has the same colour. Sliding to the
## right takes more, to the left less.
func _choose_with_wand(on_screen: Vector2) -> void:
	_is_working = true
	_is_sliding = true
	_slid_from = on_screen
	_slide = 0.0
	var older := area
	var place := _board.get_global_transform_with_canvas().affine_inverse() * on_screen
	var item := _board.item_at(place, 0.0)
	# What is cut out later comes from the layer in use, so that has to be the one tapped.
	if item != null and _mode_now == BoardArea.Mode.REPLACE and item.get_parent() != _board.active:
		_board.use_layer(item.get_parent())
	var paper := Color.TRANSPARENT
	if item is BoardPicture and (_thing == null or area != _thing or item != _thing.sheet):
		paper = BoardArea.paper_of((item as BoardPicture).image)
	var chosen := _new_area()
	var picture: Image = null
	var pixel := Vector2i.ZERO
	if paper.a > 0.0:
		# In the pixels of the picture itself, however small it is on the screen.
		var part := item.covers()
		var layer := item.get_parent() as PenLayer
		chosen = BoardArea.new(Rect2(part.position + layer.position, part.size), (item as BoardPicture).unit())
		var size := chosen.image.get_size()
		picture = await _camera.shoot([item] as Array[BoardItem], Rect2(part.position, chosen.box.size), size)
		pixel = Vector2i(((place - chosen.box.position) / chosen.unit()).floor()).clamp(Vector2i.ZERO, size - Vector2i.ONE)
		if (await _camera.find_alike(picture, paper, BoardCamera.ALIKE, true)).get_pixelv(pixel).a > 0.0:
			paper = Color.TRANSPARENT
			chosen = _new_area()
	if paper.a == 0.0:
		var size := chosen.image.get_size()
		picture = await _camera.shoot_all(chosen.box, size)
		pixel = Vector2i(on_screen).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	else:
		chosen.sheet = item
		chosen.paper = paper
	# White or black inside of a thing is rather an eye or an outline than the paper.
	var has_gaps := paper.v < 0.96 and paper.v > 0.1
	var done := NAN
	while _is_sliding or done != _slide:
		if done == _slide:
			await get_tree().process_frame
			continue
		done = _slide
		var newer := BoardArea.new(chosen.box, chosen.unit())
		newer.sheet = chosen.sheet
		newer.paper = chosen.paper
		var more := pow(2.0, done / SLIDE_DOUBLES)
		if paper.a > 0.0:
			var tolerance := BoardCamera.ALIKE / more
			var alike := await _camera.find_alike(picture, paper, tolerance, true)
			var nearly := await _camera.find_alike(picture, paper, tolerance * 2.5, true)
			newer.fill_thing(alike, nearly, await _camera.find_alike(picture, paper, tolerance * 0.4, true) if has_gaps else null, pixel)
		else:
			newer.fill_from(await _camera.find_alike(picture, picture.get_pixelv(pixel), BoardCamera.ALIKE * more), pixel)
		_join(newer, older)
	_is_working = false
	_thing = area if paper.a > 0.0 and _mode_now == BoardArea.Mode.REPLACE else null
	if _thing != null:
		thing_chosen.emit()


## An empty area as large as the view, with one pixel for each on the screen.
func _new_area() -> BoardArea:
	var to_board := _board.get_global_transform_with_canvas().affine_inverse()
	return BoardArea.new(to_board * get_viewport_rect(), to_board.get_scale().x)


func take_out(keeps: bool, area: BoardArea = self.area) -> void:
	var pieces := await separate(keeps, area)
	if not pieces.is_empty():
		set_area(null)
		cut_out.emit(pieces)


## Takes what is in the area out of the layer in use. With `keeps` it stays there as
## objects of its own, which are given back to be moved, in the order in which they lie. With `only_copies` the board stays
## as it is: whole objects are given as they are, and parts of others as new pictures.
func separate(keeps: bool, area: BoardArea = self.area, only_copies: bool = false) -> Array[BoardItem]:
	if area == null or is_busy():
		return []
	_is_working = true
	var layer := _board.active
	var bounds := area.bounds()
	bounds.position -= layer.position
	var whole: Array[BoardItem] = []
	var cut: Array[BoardItem] = []
	var pieces: Array[BoardItem] = []
	var outsides: Array[BoardItem] = []
	for item: BoardItem in layer.get_children():
		if not item.is_ink() or not bounds.intersects(item.covers(), true):
			continue
		var part := item.covers().grow(area.unit())
		var size := Vector2i.ZERO
		var mask: Image = null
		var picture: Image = null
		var source := item as BoardPicture
		if source != null:
			# In its own pixels, so that it stays as sharp as it is, and turned.
			size = source.image.get_size()
			mask = await _camera.area_on(source, area)
			picture = source.image.duplicate()
			picture.convert(Image.FORMAT_RGBA8)
		else:
			var pixel := maxf(area.unit(), maxf(part.size.x, part.size.y) / BoardArea.LARGEST)
			size = Vector2i((part.size / pixel).ceil())
			part.size = Vector2(size) * pixel
			mask = area.mask_for(Rect2(part.position + layer.position, part.size), size)
			picture = null if mask.is_invisible() else await _camera.shoot([item] as Array[BoardItem], part, size)
		if mask.is_invisible():
			continue
		var all := Rect2i(Vector2i.ZERO, size)
		var inside := BoardArea.empty(size)
		inside.blit_rect_mask(picture, mask, all, Vector2i.ZERO)
		picture.blit_rect_mask(BoardArea.empty(size), mask, all, Vector2i.ZERO)
		if inside.is_invisible():
			continue
		if picture.is_invisible():
			whole.append(item)
			pieces.append(item)
			continue
		cut.append(item)
		var taken: BoardPicture = null
		if keeps:
			taken = source.piece(inside) if source != null else BoardPicture.make_trimmed(inside, part)
		var is_alone := keeps and not only_copies and item == area.sheet and await _is_only_paper(picture)
		if taken != null and source != null:
			taken.about = source.about
			taken.role = source.role if is_alone else -1
			if is_alone:
				taken.id = item.id # So that a pose keeps its looks.
		pieces.append(taken)
		if is_alone or only_copies:
			outsides.append(null)
		else:
			# What is left of a picture is still that picture, with its mask and its changes.
			outsides.append(source.own_copy(picture) if source != null else BoardPicture.make_trimmed(picture, part))
	_is_working = false
	if whole.is_empty() and cut.is_empty():
		return []
	if not only_copies:
		_board.begin_action()
		_board.swap(cut, outsides)
		if keeps:
			var raises := false
			for piece: BoardItem in pieces:
				if piece.get_parent() == null:
					layer.add_child(piece)
					raises = true
				elif raises: # Else what was cut out would now hide it.
					layer.move_child(piece, -1)
		else:
			_board.swap(whole, [] as Array[BoardItem])
		_board.end_action()
	if not keeps:
		pieces.clear()
	return pieces


## Is nothing left on the sheet but its paper, and crumbs?
func _is_only_paper(rest: Image) -> bool:
	var alike := await _camera.find_alike(rest, area.paper, BoardCamera.ALIKE * 2.0, true)
	alike.convert(Image.FORMAT_L8)
	var thing := area.bounds().get_area() / area.sheet.covers().get_area()
	while mini(alike.get_width(), alike.get_height()) > 128:
		alike.shrink_x2()
	var other := 0
	for value: int in alike.get_data():
		other += int(value < 128)
	return other < alike.get_width() * alike.get_height() * thing * 0.03


func fill(color: Color) -> void:
	if area != null and not is_busy():
		_put_color(area, color, _board.active.get_child_count())


## The bucket colours a shape or a line that is tapped, which stays what it is, or fills
## the place between lines.
func pour_at(on_screen: Vector2, color: Color) -> void:
	var item := _board.item_at(_board.get_global_transform_with_canvas().affine_inverse() * on_screen, 0.0)
	var changes := {}
	if item is BoardShape and (item as BoardShape).form != BoardShape.Form.UNDERLINE:
		changes = {"filled": true, "fill": color}
	elif item is PenStroke or item is BoardText or item is BoardArrow:
		changes = {"color": color}
	if changes.is_empty() or area != null:
		pour(on_screen, color)
		return
	_board.begin_action()
	_board.swap([item] as Array[BoardItem], [item.with(changes)] as Array[BoardItem])
	_board.end_action()


## The bucket: fills what has the same colour here, up to the lines around it, and stays
## behind those lines. With a chosen area only inside of that.
func pour(on_screen: Vector2, color: Color) -> void:
	if is_busy():
		return
	_is_working = true
	var place := _board.get_global_transform_with_canvas().affine_inverse() * on_screen
	var item := _board.item_at(place, 0.0)
	if item != null and item.is_at(place - (item.get_parent() as PenLayer).position, 0.0) and item.is_ink():
		_board.use_layer(item.get_parent())
	else:
		item = null
	var chosen := _new_area() # Its rough edge is hidden behind the lines.
	var size := chosen.image.get_size()
	var picture := await _camera.shoot_all(chosen.box, size)
	var pixel := Vector2i((place - chosen.box.position) / chosen.unit()).clamp(Vector2i.ZERO, size - Vector2i.ONE)
	chosen.fill_from(await _camera.find_alike(picture, picture.get_pixelv(pixel)), pixel)
	var used := chosen.image.get_used_rect()
	if area != null:
		chosen = area.joined(chosen, BoardArea.Mode.INTERSECT)
	_is_working = false
	if not chosen.bounds().has_area():
		poured.emit(false, false)
		return
	_put_color(chosen, color, item.get_index() + 1 if item != null else 0)
	poured.emit(true, area == null and (used.position.x <= 0 or used.position.y <= 0 or used.end.x >= size.x or used.end.y >= size.y))


func _put_color(area: BoardArea, color: Color, place: int) -> void:
	var size := area.image.get_size()
	var flat := BoardArea.empty(size)
	flat.fill(Color(color.r * color.a, color.g * color.a, color.b * color.a, color.a))
	var picture := BoardArea.empty(size)
	picture.blit_rect_mask(flat, area.image, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	_board.begin_action()
	var filled := BoardPicture.make_trimmed(picture, Rect2(area.box.position - _board.active.position, area.box.size))
	_board.active.add_child(filled)
	_board.active.move_child(filled, place)
	_board.end_action()


func _draw() -> void:
	if _way == Way.BRUSH and not _line.is_empty():
		var tint := Color(LayerOutline.CHOSEN, 0.5)
		if _line.size() > 1:
			draw_polyline(_line, tint, brush)
		draw_circle(_line[-1], brush * 0.5, tint)
	elif _line.size() > 1:
		var closed := _line.duplicate()
		closed.append(_line[0])
		draw_polyline(closed, Color.BLACK, 3.0)
		draw_polyline(closed, Color.WHITE, 1.0)
