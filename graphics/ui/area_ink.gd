extends Node2D
## Pen and eraser while an area is chosen: they only work inside of it. A stroke is shown
## cut off at the edge at once, and becomes a picture when it is done, because only a
## picture can really end there.

const AreaInk = preload("area_ink.gd")
const AreaTool = preload("area_tool.gd")
const BoardArea = preload("board_area.gd")
const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const LayerOutline = preload("layer_outline.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PenSample = preload("pen_sample.gd")
const PenStroke = preload("stroke.gd")

## A stroke was wholly outside.
signal missed

## Pixels on the screen that become one of the picture, so that zooming in stays sharp.
const FINENESS: float = 0.5

var _board: PenBoard = null
var _camera: BoardCamera = null
var _tool: AreaTool = null
var _clip: Sprite2D = Sprite2D.new()
## Lies in the clip as the layer lies on the screen.
var _on_layer: Node2D = Node2D.new()
var _stroke: PenStroke = null
## Place and radius of the eraser on the layer.
var _rubbed: Array[Vector3] = []
var _is_erasing: bool = false
## What is drawn but not yet a picture; one can go on drawing meanwhile.
var _waiting: Array[Callable] = []
var _is_working: bool = false


func use_board(board: PenBoard, camera: BoardCamera, tool: AreaTool) -> void:
	_board = board
	_camera = camera
	_tool = tool
	_clip.centered = false
	_clip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_clip.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	add_child(_clip)
	_clip.add_child(_on_layer)


func is_drawing() -> bool:
	return _stroke != null or _is_erasing


func is_busy() -> bool:
	return is_drawing() or _is_working


func start_stroke(sample: PenSample, color: Color, thickness: float) -> void:
	_stroke = PenStroke.new()
	_stroke.color = color
	_stroke.thickness = thickness
	_follow()
	_on_layer.add_child(_stroke)
	_stroke.add_sample(sample)


func start_erasing(sample: PenSample, radius: float) -> void:
	_is_erasing = true
	_rubbed = [Vector3(sample.position.x, sample.position.y, radius)]


func move(sample: PenSample, radius: float) -> void:
	if _stroke != null:
		_stroke.add_sample(sample)
	elif _is_erasing and Vector2(_rubbed[-1].x, _rubbed[-1].y).distance_to(sample.position) > radius * 0.2:
		_rubbed.append(Vector3(sample.position.x, sample.position.y, radius))
		queue_redraw()


func stop() -> void:
	if _stroke != null:
		_stroke.finish()
		_waiting.append(_put_down.bind(_stroke, _tool.area, _board.active))
	elif _is_erasing:
		_waiting.append(_rub_out.bind(_rubbed.duplicate(), _tool.area, _board.active))
	_stroke = null
	_is_erasing = false
	_rubbed.clear()
	queue_redraw()
	if _is_working:
		return
	_is_working = true
	while not _waiting.is_empty():
		await _waiting.pop_front().call()
	_is_working = false


func _process(_delta: float) -> void:
	if is_busy():
		_follow()


func _follow() -> void:
	if _tool.area == null:
		return
	var to_screen := _board.get_global_transform_with_canvas()
	_clip.texture = _tool.area.texture()
	_clip.position = to_screen * _tool.area.box.position
	_clip.scale = to_screen.get_scale() * _tool.area.unit()
	_on_layer.transform = _clip.transform.affine_inverse() * _board.active.get_global_transform_with_canvas()


func _put_down(stroke: PenStroke, area: BoardArea, layer: PenLayer) -> void:
	var bounds := area.bounds()
	bounds.position -= layer.position
	var part := stroke.covers().intersection(bounds)
	var pixel := FINENESS / _board.get_global_transform_with_canvas().get_scale().x
	pixel = maxf(pixel, maxf(part.size.x, part.size.y) / BoardArea.LARGEST)
	var size := Vector2i((part.size / pixel).ceil())
	var inside := BoardArea.empty(size.max(Vector2i.ONE))
	if part.has_area():
		part.size = Vector2(size) * pixel
		# The camera wants it on its layer; nobody else sees it there.
		var twin := stroke.copy(Transform2D.IDENTITY, 1.0)
		twin.visibility_layer = 0
		layer.add_child(twin)
		var picture := await _camera.shoot([twin] as Array[BoardItem], part, size)
		layer.remove_child(twin)
		twin.free()
		inside.blit_rect_mask(picture, area.mask_for(Rect2(part.position + layer.position, part.size), size),
			Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	if inside.is_invisible():
		missed.emit()
	else:
		_board.begin_action()
		layer.add_child(BoardPicture.make_trimmed(inside, part))
		_board.end_action()
	stroke.queue_free()


func _rub_out(rubbed: Array[Vector3], area: BoardArea, layer: PenLayer) -> void:
	var part := Rect2(rubbed[0].x, rubbed[0].y, 0.0, 0.0)
	for one: Vector3 in rubbed:
		part = part.merge(Rect2(one.x, one.y, 0.0, 0.0).grow(one.z))
	part.position += layer.position
	part = part.intersection(area.bounds())
	if not part.has_area():
		missed.emit()
		return
	var way := BoardArea.new(part, area.unit())
	for i: int in rubbed.size():
		var from := rubbed[maxi(i - 1, 0)]
		var to := rubbed[i]
		BoardArea.fill_way(way.image, (Vector2(from.x, from.y) + layer.position - way.box.position) / way.unit(),
			(Vector2(to.x, to.y) + layer.position - way.box.position) / way.unit(), to.z / way.unit(), Color.WHITE)
	await _tool.take_out(false, area.joined(way, BoardArea.Mode.INTERSECT))


## Where the eraser went, until that is gone.
func _draw() -> void:
	if _rubbed.is_empty():
		return
	var to_screen := _board.active.get_global_transform_with_canvas()
	for one: Vector3 in _rubbed:
		draw_circle(to_screen * Vector2(one.x, one.y), one.z * to_screen.get_scale().x, Color(LayerOutline.CHOSEN, 0.12))
