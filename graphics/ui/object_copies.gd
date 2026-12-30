extends RefCounted
## What was copied last: the objects, to paste them here again, and a picture of them on
## the computer's clipboard, for other programs.

const BoardArrow = preload("board_arrow.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const ObjectCopies = preload("object_copies.gd")
const PenLayer = preload("layer.gd")

const PATH: String = "user://copied.png"

var _items: Array[BoardItem] = []
## The picture given away with them. While it is on the clipboard, nothing was copied since.
var _given: PackedByteArray = PackedByteArray()
var _pasted: int = 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for item: BoardItem in _items: # Its own functions can no longer be called here.
			item.free()


func _forget() -> void:
	for item: BoardItem in _items:
		item.free()
	_items.clear()


func take(items: Array[BoardItem]) -> void:
	_forget()
	_pasted = 0
	var in_order := items.duplicate()
	in_order.sort_custom(func(a: BoardItem, b: BoardItem) -> bool: return b.is_greater_than(a))
	var offsets: Array[Vector2] = []
	for item: BoardItem in in_order:
		offsets.append((item.get_parent() as PenLayer).position)
	_items = twins(in_order, offsets)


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
	if DisplayServer.get_name() != "X11":
		return "Copied for this board. As a picture for other programs it only works on Linux with X11 so far."
	if picture.save_png(PATH) != OK or OS.create_process("xclip",
			["-selection", "clipboard", "-t", "image/png", "-i", ProjectSettings.globalize_path(PATH)]) < 0:
		return "Copied for this board, but not as a picture: the program xclip did not start."
	return ""


func is_newest(on_clipboard: Image) -> bool:
	return not _items.is_empty() and (on_clipboard == null or _bytes_of(on_clipboard) == _given)


static func _bytes_of(picture: Image) -> PackedByteArray:
	var same := picture.duplicate() as Image
	same.convert(Image.FORMAT_RGBA8)
	return same.get_data()


## New copies on this layer, each time a little further away.
func put_on(layer: PenLayer, step: float) -> Array[BoardItem]:
	_pasted += 1
	var offsets: Array[Vector2] = []
	for item: BoardItem in _items:
		offsets.append(Vector2.ONE * step * _pasted - layer.position)
	var pasted := twins(_items, offsets)
	for twin: BoardItem in pasted:
		layer.add_child(twin)
	return pasted
