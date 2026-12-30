extends RefCounted
## One picture asked from the generator: what is known about it, and how it comes on the
## board. A whole picture, a changed part of one, or a new part around one.

const BoardArea = preload("board_area.gd")
const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")

var about: String = ""
var role: int = -1
## Where it comes on the board.
var box: Rect2 = Rect2()
## For a changed part: the change comes only in this mask, and only within the picture.
var mask: Image = null
var within: Image = null
## The picture it changes: its `id`, its `mask`, and where it was (`from`).
var changing: Dictionary = {}
## The plan of the `ExtendFrame`, with the ids of its `sources` and where the first of
## them was (`from`); empty for any other picture.
var extending: Dictionary = {}
## Where the answer is kept until it is on the board.
var folder: String = ""
## What came back.
var picture: BoardPicture = null


## Makes `picture` of what came back; returns why not, or "".
func take(image: Image, camera: BoardCamera) -> String:
	image.convert(Image.FORMAT_RGBA8)
	image.premultiply_alpha()
	if mask != null:
		mask.resize(image.get_width(), image.get_height(), Image.INTERPOLATE_NEAREST)
		within.resize(image.get_width(), image.get_height(), Image.INTERPOLATE_NEAREST)
		var soft := await camera.masked(image, mask)
		image = BoardArea.empty(soft.get_size()) # The soft edge must not go beyond the picture.
		image.blit_rect_mask(soft, within, Rect2i(Vector2i.ZERO, soft.get_size()), Vector2i.ZERO)
	if not extending.is_empty():
		if image.get_size() != extending.whole:
			return "it came back in another size"
		# Black, because pictures have their colours multiplied by their alpha; Godot's TRANSPARENT is white.
		image.fill_rect(extending.hole, Color(0.0, 0.0, 0.0, 0.0))
	picture = BoardPicture.make_trimmed(image, box)
	if picture == null:
		return "the picture that came back is empty"
	picture.about = about
	picture.role = role
	return ""


## This box, moved to the right until nothing is in it.
static func first_free(board: PenBoard, box: Rect2, gap: float) -> Rect2:
	var is_free := false
	while not is_free:
		is_free = true
		for layer: PenLayer in board.get_children():
			for item: BoardItem in layer.get_children() if layer.visible else []:
				var covered := Rect2(item.covers().position + layer.position, item.covers().size)
				if covered.intersects(box):
					box.position.x = covered.end.x + gap
					is_free = false
	return box


## This picture and what was changed in it before.
static func with_changes(board: PenBoard, of: BoardPicture) -> Array[BoardItem]:
	var those: Array[BoardItem] = [of]
	for layer: PenLayer in board.get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			if item is BoardPicture and (item as BoardPicture).part_of == of.id:
				those.append(item)
	return those


## Just above the picture it belongs to and its earlier changes, so that what stands in
## front of that stays in front. The mask goes with it, and the next one starts clean.
func put_change(board: PenBoard) -> void:
	var above: PenLayer = null
	var source := board.find(changing.id) as BoardPicture
	if source != null:
		picture.part_of = source.id
		picture.made_with = changing.mask
		above = _front_of(with_changes(board, source))
		_follow(source, changing.from)
	# One may have drawn another mask meanwhile; that is for the next change.
	var is_used: bool = source != null and source.mask == changing.mask
	board.add_on_new_layer(picture, "Changed part", above, source if is_used else null, source.with({"mask": null}) if is_used else null)


## Just above the picture it belongs to; returns what is left of that.
func put_extension(board: PenBoard) -> Array[BoardItem]:
	var sources: Array[BoardItem] = []
	for id: int in extending.sources:
		var item := board.find(id)
		if item != null:
			sources.append(item)
	if not sources.is_empty() and sources[0].id == extending.sources[0]:
		_follow(sources[0], extending.from)
	board.add_on_new_layer(picture, "Extended part", _front_of(sources))
	return sources


func _front_of(items: Array[BoardItem]) -> PenLayer:
	var front: PenLayer = null
	for item: BoardItem in items:
		if front == null or item.get_parent().get_index() > front.get_index():
			front = item.get_parent()
	return front


## The other picture may have been moved meanwhile.
func _follow(other: BoardItem, from: Rect2) -> void:
	var now := other.covers()
	now.position += (other.get_parent() as PenLayer).position
	if now.size.is_equal_approx(from.size):
		picture.box.position += now.position - from.position
