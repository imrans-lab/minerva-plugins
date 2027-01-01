extends RefCounted
## A board as Minerva keeps it, in a .mgraphic file or in a project: a Dictionary with only
## what JSON knows, and the pictures in it as PNG. An instance stands for one open board.

const BoardArrow = preload("board_arrow.gd")
const BoardBubble = preload("board_bubble.gd")
const BoardFile = preload("board_file.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardPose = preload("board_pose.gd")
const BoardShape = preload("board_shape.gd")
const BoardShot = preload("board_shot.gd")
const BoardText = preload("board_text.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PenStroke = preload("stroke.gd")
const PoseBody = preload("pose_body.gd")
const TextLook = preload("text_look.gd")

## 1 and 2 were the graphics editors before this one.
const VERSION: int = 3
## Shapes and arrows have these as well.
const FIGURE: Array[String] = ["color", "angle", "thickness", "unit", "text", "letters", "look", "ink"]
const KEPT: Dictionary = {
	"drawing": ["color", "angle", "thickness"],
	"text": ["color", "text", "letters", "look", "at", "angle"],
	"shape": ["form", "box", "filled", "fill", "added", "grows"],
	"bubble": ["form", "box", "filled", "fill", "added", "sized", "has_tail", "tip", "bend", "lean", "width"],
	"arrow": ["heads", "route", "held", "spots_held", "ends"],
	"picture": ["color", "angle", "about", "role", "part_of"],
	"person": ["color", "body", "view", "flat", "unseen", "at", "metre", "tilt"],
	"shot": ["box"]}
const LOOK: Array[String] = ["font_name", "bold", "italic", "underline", "strikethrough"]
const BODY: Array[String] = ["hips", "chest", "head", "middles", "ends", "pins"]
const LAYER: Array[String] = ["title", "tint", "opacity", "position", "visible", "locked"]

## PNGs of the pictures as text, from the last time, because making them takes long. A
## picture's pixels never change between two actions.
var _packed: Dictionary = {}


func pack(board: PenBoard, more: Dictionary) -> Dictionary:
	var images: Array[Image] = []
	var layers: Array[Dictionary] = []
	for layer: PenLayer in board.get_children():
		var kept := _values_of(layer, LAYER)
		kept["items"] = layer.get_children().map(func(item: BoardItem) -> Dictionary: return _pack(item, images))
		layers.append(kept)
	var pngs: Dictionary = {}
	for image: Image in images:
		pngs[image] = _packed[image] if image in _packed else Marshalls.raw_to_base64(image.save_png_to_buffer())
	_packed = pngs
	return {"version": VERSION, "layers": layers, "active": board.active.get_index(),
		"more": JSON.from_native(more), "pictures": images.map(func(image: Image) -> String: return pngs[image])}


## {"layers", "active", "more"}, or {"error"}. Nothing in it is run, only read.
func unpack(state: Dictionary) -> Dictionary:
	var version: Variant = state.get("version")
	if version is not int and version is not float or state.get("layers") is not Array or state.layers.is_empty():
		return {"error": "it is not a board"}
	if version > VERSION:
		return {"error": "it was made by a newer version of Graphics"}
	if version < VERSION:
		return {"error": "it was made by an older version of Graphics"}
	for kept: Variant in state.layers:
		if not _is_whole(kept):
			return {"error": "a part of it is damaged"}
	var textures: Dictionary[int, ImageTexture] = {}
	var pictures: Array[Image] = []
	for text: Variant in state.get("pictures", []):
		var image := Image.new()
		if text is not String or image.load_png_from_buffer(Marshalls.base64_to_raw(text)) != OK:
			return {"error": "a picture in it is damaged"}
		image.convert(Image.FORMAT_RGBA8)
		pictures.append(image)
		_packed[image] = text
	var layers: Array[PenLayer] = []
	var ids: Dictionary = {}
	var error := ""
	for kept: Dictionary in state.layers:
		var layer := PenLayer.new()
		layers.append(layer)
		_give(layer, LAYER, kept)
		for one: Dictionary in kept.get("items", []):
			var item := _unpack(one, pictures, textures)
			if item == null:
				error = "a part of it is missing or unknown (%s)" % one.get("kind", "?")
				break
			ids[int(one.id)] = item.id
			layer.add_child(item)
	if error != "":
		for layer: PenLayer in layers:
			layer.free()
		return {"error": error}
	# Every item has a new id, so the arrows and the changes of pictures must learn them.
	for layer: PenLayer in layers:
		for item: BoardItem in layer.get_children():
			if item is BoardPicture:
				(item as BoardPicture).part_of = ids.get((item as BoardPicture).part_of, 0)
			if item is BoardArrow:
				var arrow := item as BoardArrow
				for i: int in 2:
					arrow.held[i] = ids.get(arrow.held[i], 0)
	return {"layers": layers, "active": clampi(int(state.get("active", 0)), 0, layers.size() - 1),
		"more": JSON.to_native(state.get("more", {}))}


## Has a layer all that is needed to read it? Checked before anything is made of it.
static func _is_whole(layer: Variant) -> bool:
	if layer is not Dictionary or layer.get("items") is not Array:
		return false
	return layer.items.all(func(one: Variant) -> bool:
		if one is not Dictionary or one.get("kind") is not String or one.kind not in KEPT or not (one.get("id") is int or one.get("id") is float):
			return false
		if not _kept(one.kind).all(func(name: String) -> bool: return name in one):
			return false
		match one.kind:
			"drawing":
				return one.get("samples") is String and Marshalls.base64_to_raw(one.samples).size() % 32 == 0
			"picture":
				return JSON.to_native(one.get("box")) is Rect2
			"arrow":
				return ["held", "spots_held", "ends"].all(func(name: String) -> bool:
					var pair: Variant = JSON.to_native(one[name])
					return typeof(pair) >= TYPE_ARRAY and pair.size() == 2)
		return true)


static func _kept(kind: String) -> Array:
	return (FIGURE as Array) + KEPT[kind] if kind in ["shape", "bubble", "arrow"] else KEPT[kind]


static func _name_of(item: BoardItem) -> String:
	return "bubble" if item is BoardBubble else "shape" if item is BoardShape else "shot" if item is BoardShot else item.kind()


static func _pack(item: BoardItem, images: Array[Image]) -> Dictionary:
	var kind := _name_of(item)
	var kept := _values_of(item, _kept(kind))
	kept["kind"] = kind
	kept["id"] = item.id
	if item is PenStroke:
		kept["samples"] = (item as PenStroke).packed()
	elif item is BoardPicture:
		var picture := item as BoardPicture
		for one: Array in [["picture", picture.image], ["mask", picture.mask], ["made_with", picture.made_with]]:
			if one[1] != null:
				if one[1] not in images:
					images.append(one[1])
				kept[one[0]] = images.find(one[1])
		kept["box"] = JSON.from_native(picture.box)
	return kept


static func _unpack(kept: Dictionary, pictures: Array[Image], textures: Dictionary[int, ImageTexture]) -> BoardItem:
	var item: BoardItem = null
	match kept.get("kind"):
		"drawing":
			item = PenStroke.new()
		"text":
			item = BoardText.new()
		"shape":
			item = BoardShape.new()
		"bubble":
			item = BoardBubble.new()
		"arrow":
			item = BoardArrow.new()
		"person":
			item = BoardPose.new()
		"shot":
			item = BoardShot.new()
		"picture":
			var image := _picture_at(pictures, int(kept.get("picture", -1)))
			if image == null:
				return null
			var index := int(kept.picture)
			item = BoardPicture.make(image, JSON.to_native(kept.box), textures.get(index))
			textures[index] = (item as BoardPicture).texture()
			if "mask" in kept:
				(item as BoardPicture).mask = _picture_at(pictures, int(kept.mask))
			if "made_with" in kept:
				(item as BoardPicture).made_with = _picture_at(pictures, int(kept.made_with))
		_:
			return null
	_give(item, _kept(kept.kind), kept)
	if item is PenStroke:
		(item as PenStroke).unpack(kept.get("samples", ""))
	return item


static func _picture_at(pictures: Array[Image], index: int) -> Image:
	return pictures[index] if index >= 0 and index < pictures.size() else null


static func _values_of(thing: Object, names: Array) -> Dictionary:
	var kept: Dictionary = {}
	for name: String in names:
		var value: Variant = thing.get(name)
		kept[name] = (_values_of(value, LOOK) if value is TextLook else _values_of(value, BODY) if value is PoseBody
			else JSON.from_native(value))
	return kept


static func _give(thing: Object, names: Array, kept: Dictionary) -> void:
	for name: String in names:
		if name not in kept:
			continue
		if name == "look" or name == "body":
			var inner: Object = TextLook.new() if name == "look" else PoseBody.new()
			_give(inner, LOOK if name == "look" else BODY, kept[name])
			thing.set(name, inner)
			continue
		var value: Variant = JSON.to_native(kept[name])
		if thing.get(name) is Array:
			# The arrays have types, which a file does not know.
			var typed: Array = thing.get(name).duplicate()
			typed.assign(value)
			value = typed
		thing.set(name, value)
