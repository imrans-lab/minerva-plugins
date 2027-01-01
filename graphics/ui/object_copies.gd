extends RefCounted
## What was copied last: the objects, to paste them here again, and a picture of them on
## the computer's clipboard, for other programs.

const BoardArea = preload("board_area.gd")
const BoardArrow = preload("board_arrow.gd")
const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const ObjectCopies = preload("object_copies.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")

const PATH: String = "user://copied.png"
const GIVING_MS: int = 1500

var _items: Array[BoardItem] = []
## The picture given away with them, and the one that was on the clipboard before, which
## stays there where giving fails. While it is one of them, nothing was copied since.
var _given: PackedByteArray = PackedByteArray()
var _older: PackedByteArray = PackedByteArray()
var _pasted: int = 0
## Another program holds the clipboard only a moment after the copying.
var _taken_ms: int = -GIVING_MS


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for item: BoardItem in _items: # Its own functions can no longer be called here.
			item.free()


func _forget() -> void:
	for item: BoardItem in _items:
		item.free()
	_items.clear()


## Pictures that are on no layer were made for this. They lie as if they were on `layer`.
func take(items: Array[BoardItem], layer: PenLayer = null) -> void:
	_forget()
	_pasted = 0
	_taken_ms = Time.get_ticks_msec()
	var in_order := items.duplicate()
	if items.all(func(item: BoardItem) -> bool: return item.is_inside_tree()):
		in_order.sort_custom(func(a: BoardItem, b: BoardItem) -> bool: return b.is_greater_than(a))
	var offsets: Array[Vector2] = []
	for item: BoardItem in in_order:
		offsets.append(((item.get_parent() if item.is_inside_tree() else layer) as PenLayer).position)
	_items = twins(in_order, offsets)
	for item: BoardItem in items:
		if item.get_parent() == null:
			item.free()


func is_empty() -> bool:
	return _items.is_empty()


## What was copied, as other programs want it; null when that is nothing.
func picture(camera: BoardCamera) -> Image:
	if _items.is_empty():
		return null
	var part := _items[0].covers()
	for item: BoardItem in _items:
		part = part.merge(item.covers())
	var nowhere: Array[Vector2] = []
	nowhere.resize(_items.size())
	var size := Vector2i((part.size / pixel_for(_items, part)).round()).max(Vector2i.ONE)
	return await camera.for_file(await camera.shoot_loose(twins(_items, nowhere), part, size))


## How large a pixel may be on the board, so that the sharpest of the pictures keeps its
## detail; drawings alone get 2048 pixels.
static func pixel_for(items: Array[BoardItem], part: Rect2) -> float:
	var are_pictures := not items.is_empty() and items.all(func(item: BoardItem) -> bool: return item is BoardPicture)
	var pixel := INF if are_pictures else maxf(part.size.x, part.size.y) / 2048.0
	for item: BoardItem in items:
		if item is BoardPicture:
			pixel = minf(pixel, (item as BoardPicture).unit())
	return maxf(pixel, maxf(part.size.x, part.size.y) / BoardArea.LARGEST)


## Copies whose arrows hold the copied shapes. A mask is a tool, not part of the picture,
## so it is not copied.
static func twins(items: Array[BoardItem], offsets: Array[Vector2]) -> Array[BoardItem]:
	var made: Array[BoardItem] = []
	var ids: Dictionary = {}
	for i: int in items.size():
		var twin := items[i].copy(Transform2D(0.0, offsets[i]), 1.0)
		ids[items[i].id] = twin.id
		made.append(twin)
	for twin: BoardItem in made:
		if twin is BoardPicture:
			(twin as BoardPicture).mask = null
			(twin as BoardPicture).part_of = ids.get((twin as BoardPicture).part_of, 0)
		if twin is BoardArrow:
			var arrow := twin as BoardArrow
			for i: int in 2:
				if arrow.held[i] not in ids:
					# What it held was not copied, so it ends where it ended.
					arrow.ends[i] = arrow.shown_end(i)
				arrow.held[i] = ids.get(arrow.held[i], 0)
	return made


## Puts the picture on the clipboard, which Godot itself cannot do. Says what went wrong.
func give_away(picture: Image) -> String:
	_given = _bytes_of(picture)
	_older = _bytes_of(DisplayServer.clipboard_get_image()) if DisplayServer.clipboard_has_image() else PackedByteArray()
	if DisplayServer.get_name() != "X11":
		return "Copied for this board. As a picture for other programs it only works on Linux with X11 so far."
	if picture.save_png(PATH) != OK or OS.create_process("xclip",
			["-selection", "clipboard", "-t", "image/png", "-i", ProjectSettings.globalize_path(PATH)]) < 0:
		return "Copied for this board, but not as a picture: the program xclip did not start."
	# Once it is there, the older one can only come back by being copied again.
	(Engine.get_main_loop() as SceneTree).create_timer(GIVING_MS / 1000.0).timeout.connect(_retire_older)
	return ""


func _retire_older() -> void:
	if DisplayServer.clipboard_has_image() and _bytes_of(DisplayServer.clipboard_get_image()) == _given:
		_older = PackedByteArray()


func is_newest(on_clipboard: Image) -> bool:
	return not _items.is_empty() and (on_clipboard == null or Time.get_ticks_msec() - _taken_ms < GIVING_MS or _bytes_of(on_clipboard) in [_given, _older])


static func _bytes_of(picture: Image) -> PackedByteArray:
	var same := picture.duplicate() as Image
	same.convert(Image.FORMAT_RGBA8)
	return same.get_data()


## New copies on the layer in use, each time a little further away, as one step for Undo.
func put_on(board: PenBoard, step: float) -> Array[BoardItem]:
	var layer := board.active
	_pasted += 1
	var offsets: Array[Vector2] = []
	for item: BoardItem in _items:
		offsets.append(Vector2.ONE * step * _pasted - layer.position)
	var pasted := twins(_items, offsets)
	board.begin_action()
	for twin: BoardItem in pasted:
		layer.add_child(twin)
	board.end_action()
	return pasted
