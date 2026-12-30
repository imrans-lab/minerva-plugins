extends Node
## Smears what is on the layer in use, like a finger on wet paint.
##
## While the pen is down the layer is shown as one picture, and each frame the graphics
## card smears it a bit further. Afterwards only the objects that were touched become a
## picture; all others stay as they are.

const BoardArea = preload("board_area.gd")
const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PenStroke = preload("stroke.gd")
const SmudgeTool = preload("smudge_tool.gd")

signal finished(objects: int)

## How far colour is carried, in finger sizes.
const MEMORY: float = 2.5
const LIGHTEST: float = 0.35

## The finger's width on the screen.
var size: float = 40.0

var _board: PenBoard = null
var _camera: BoardCamera = null
var _layer: PenLayer = null
## The part of the layer one sees, and its pixels.
var _part: Rect2 = Rect2()
var _pixels: Vector2i = Vector2i.ZERO
var _unit: float = 1.0
## The way of the finger: place on the layer and radius there.
var _way: Array[Vector3] = []
var _smeared: int = 0
var _is_down: bool = false
var _is_finishing: bool = false
## Movements that came while the last smear was being finished.
var _waiting: Array[Array] = []
var _sides: Array[SubViewport] = []
var _next: int = 0
var _now: Texture2D = null
var _shown: RID = RID()
var _look: ShaderMaterial = ShaderMaterial.new()
var _area: BoardArea = null


func use_board(board: PenBoard, camera: BoardCamera) -> void:
	_board = board
	_camera = camera
	_look.shader = preload("picture.gdshader")
	for i: int in 2:
		var side := SubViewport.new()
		side.transparent_bg = true
		side.disable_3d = true
		side.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var sheet := ColorRect.new()
		sheet.material = ShaderMaterial.new()
		sheet.material.shader = preload("smudge.gdshader")
		side.add_child(sheet)
		add_child(side)
		_sides.append(side)


func is_busy() -> bool:
	return _layer != null


func radius_for(pressure: float) -> float:
	return size * 0.5 * lerpf(LIGHTEST, 1.0, pressure)


## `place` is on the layer in use. Only inside `area`, when there is one.
func start(place: Vector2, radius: float, area: BoardArea) -> void:
	if is_busy():
		_waiting.append(["start", place, radius, area])
		return
	_layer = _board.active
	_is_down = true
	_area = area
	_way = [Vector3(place.x, place.y, radius)]
	_smeared = 0
	var to_layer := _layer.get_global_transform_with_canvas().affine_inverse()
	var view := _layer.get_viewport_rect()
	_part = to_layer * view
	_pixels = Vector2i(view.size)
	_unit = to_layer.get_scale().x
	var items: Array[BoardItem] = []
	items.assign(_ink())
	if items.is_empty():
		return
	var picture := await _camera.shoot(items, _part, _pixels)
	_now = ImageTexture.create_from_image(picture)
	for item: BoardItem in items:
		item.visibility_layer = 0
	_shown = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(_shown, _layer.get_canvas_item())
	RenderingServer.canvas_item_set_material(_shown, _look.get_rid())
	RenderingServer.canvas_item_set_visibility_layer(_shown, BoardCamera.SEEN)
	for side: SubViewport in _sides:
		side.size = _pixels
		(side.get_child(0) as ColorRect).size = _pixels
		var sheet := (side.get_child(0) as ColorRect).material as ShaderMaterial
		sheet.set_shader_parameter("has_area", area != null)
		sheet.set_shader_parameter("area", ImageTexture.create_from_image(
			area.mask_for(Rect2(_part.position + _layer.position, _part.size), _pixels)) if area != null else null)
	_show()


func move(place: Vector2, radius: float) -> void:
	if not _waiting.is_empty() or _is_finishing:
		_waiting.append(["move", place, radius])
	elif _is_down:
		_way.append(Vector3(place.x, place.y, radius))


func stop() -> void:
	if not _waiting.is_empty() or _is_finishing:
		_waiting.append(["stop"])
	else:
		_is_down = false


func _process(_delta: float) -> void:
	if _layer == null or _is_finishing:
		return
	if _now != null and _smeared < _way.size() - 1:
		_smear()
	elif not _is_down and (_now != null or _layer.get_child_count() == 0):
		_finish()


## One pass from where the finger was in the last frame to where it is now.
func _smear() -> void:
	var from := _way[_smeared]
	_smeared = _way.size() - 1
	var to := _way[_smeared]
	var side := _sides[_next]
	var sheet := (side.get_child(0) as ColorRect).material as ShaderMaterial
	var radius := maxf(from.z, to.z) / _unit
	sheet.set_shader_parameter("before", _now)
	sheet.set_shader_parameter("a", (Vector2(from.x, from.y) - _part.position) / _unit)
	sheet.set_shader_parameter("b", (Vector2(to.x, to.y) - _part.position) / _unit)
	sheet.set_shader_parameter("radius", radius)
	sheet.set_shader_parameter("memory", radius * 2.0 * MEMORY)
	side.render_target_update_mode = SubViewport.UPDATE_ONCE
	_now = side.get_texture()
	_next = 1 - _next
	_show()


func _show() -> void:
	RenderingServer.canvas_item_clear(_shown)
	RenderingServer.canvas_item_add_texture_rect(_shown, _part, _now.get_rid())


func _finish() -> void:
	_is_finishing = true
	var touched: Array[BoardItem] = []
	for item: BoardItem in _ink():
		if _is_touched(item):
			touched.append(item)
	if _way.size() > 1 and not touched.is_empty():
		await RenderingServer.frame_post_draw # The last pass may not be drawn yet.
		await _put_down(touched)
	if _shown.is_valid():
		RenderingServer.free_rid(_shown)
		_shown = RID()
	for item: BoardItem in _ink() + touched:
		if is_instance_valid(item):
			item.visibility_layer = BoardCamera.SEEN
	for side: SubViewport in _sides:
		var sheet := (side.get_child(0) as ColorRect).material as ShaderMaterial
		sheet.set_shader_parameter("before", null)
		sheet.set_shader_parameter("area", null)
	_now = null
	_layer = null
	_is_finishing = false
	_replay()


func _replay() -> void:
	var waiting := _waiting
	_waiting = []
	for i: int in waiting.size():
		if waiting[i][0] == "start" and is_busy():
			_waiting = waiting.slice(i)
			return
		match waiting[i][0]:
			"start": start(waiting[i][1], waiting[i][2], waiting[i][3])
			"move": move(waiting[i][1], waiting[i][2])
			"stop": stop()


func _ink() -> Array[Node]:
	return _layer.get_children().filter(func(item: BoardItem) -> bool: return item.is_ink())


func _is_touched(item: BoardItem) -> bool:
	for i: int in range(1, _way.size()):
		var a := Vector2(_way[i - 1].x, _way[i - 1].y)
		var b := Vector2(_way[i].x, _way[i].y)
		var radius := maxf(_way[i - 1].z, _way[i].z) + 2.0 * _unit
		if item.is_near(a, b, radius) and (item.is_touched_by(a, b, radius) if item is not PenStroke
				else (item as PenStroke).cut(a, b, radius) != null):
			return true
	return false


## The touched objects as they were, with the smeared way on them, as one picture.
func _put_down(touched: Array[BoardItem]) -> void:
	var smeared := _now.get_image()
	smeared.convert(Image.FORMAT_RGBA8)
	var way := BoardArea.empty(_pixels)
	for i: int in range(1, _way.size()):
		BoardArea.fill_way(way, (Vector2(_way[i - 1].x, _way[i - 1].y) - _part.position) / _unit,
			(Vector2(_way[i].x, _way[i].y) - _part.position) / _unit, maxf(_way[i - 1].z, _way[i].z) / _unit + 1.0, Color.WHITE)
	var used := way.get_used_rect()
	var all := Rect2(_part.position + Vector2(used.position) * _unit, Vector2(used.size) * _unit)
	var pixel := _unit
	for item: BoardItem in touched:
		all = all.merge(item.covers())
		if item is BoardPicture:
			pixel = minf(pixel, (item as BoardPicture).unit())
	pixel = maxf(pixel, maxf(all.size.x, all.size.y) / BoardArea.LARGEST)
	# On the same pixels as the view, so that nothing is blurred by half a pixel.
	var first := ((all.position - _part.position) / pixel).floor()
	var count := Vector2i((((all.end - _part.position) / pixel).ceil() - first).min(Vector2.ONE * BoardArea.LARGEST))
	all = Rect2(_part.position + first * pixel, Vector2(count) * pixel)
	var picture := await _camera.shoot(touched, all, count)
	if not is_equal_approx(pixel, _unit):
		var larger := Vector2i((Vector2(_pixels) * _unit / pixel).round())
		used = Rect2i(Vector2i((Vector2(used.position) * _unit / pixel).floor()), Vector2i((Vector2(used.size) * _unit / pixel).ceil()))
		smeared = _scaled_part(smeared, larger, used)
		way = _scaled_part(way, larger, used)
		picture.blit_rect_mask(smeared, way, Rect2i(Vector2i.ZERO, used.size), used.position - Vector2i(first))
	else:
		picture.blit_rect_mask(smeared, way, used, used.position - Vector2i(first))
	var made := BoardPicture.make_trimmed(picture, all)
	if made == null:
		return
	_board.begin_action()
	var by: Array[BoardItem] = [made]
	_board.swap(touched.slice(-1), by)
	_board.swap(touched.slice(0, -1), [] as Array[BoardItem])
	_board.end_action()
	finished.emit(touched.filter(func(item: BoardItem) -> bool: return item is not BoardPicture).size())


## The part of a picture it would have at another size, without making all of that.
static func _scaled_part(picture: Image, larger: Vector2i, part: Rect2i) -> Image:
	var ratio := Vector2(picture.get_size()) / Vector2(larger)
	var from := Rect2i(Vector2i((Vector2(part.position) * ratio).round()), Vector2i((Vector2(part.size) * ratio).round()).max(Vector2i.ONE))
	var region := picture.get_region(from)
	region.resize(part.size.x, part.size.y, Image.INTERPOLATE_NEAREST if ratio.x > 1.0 else Image.INTERPOLATE_BILINEAR)
	return region
