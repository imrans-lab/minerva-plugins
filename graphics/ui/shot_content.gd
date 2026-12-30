extends RefCounted
## What a shot frame shows, sorted for the picture generator: the people standing in it,
## the picture that gives each of them their looks, and everything else as the scene.

const BoardBubble = preload("board_bubble.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardPose = preload("board_pose.gd")
const BoardShot = preload("board_shot.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PicturePrompt = preload("picture_prompt.gd")
const PictureSlot = preload("picture_slot.gd")
const ShotContent = preload("shot_content.gd")

## A picture that fills this much of the frame is the scene, not a character.
const FILLS: float = 0.6
## So much, and nothing else in the frame: the scene is finished already.
const FILLS_ALL: float = 0.95

var frame: Rect2 = Rect2()
## From left to right, as the words name them.
var people: Array[BoardPose] = []
## For each person the picture with their looks, or null.
var cast: Array[BoardPicture] = []
## Everything else in the frame.
var scene: Array[BoardItem] = []
## The pictures a person can get their looks from.
var faces: Array[BoardPicture] = []


static func of(board: PenBoard, shot: BoardShot) -> ShotContent:
	var content := ShotContent.new()
	content.frame = shot.frame()
	for layer: PenLayer in board.get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			# Words are put over a finished picture; a generator would only garble them.
			if item.is_ink() and item is not BoardBubble:
				content._sort_in(item, _box_of(item))
	content.people.sort_custom(func(a: BoardPose, b: BoardPose) -> bool:
		return _box_of(a).get_center().x < _box_of(b).get_center().x)
	content._cast_people()
	return content


static func _box_of(item: BoardItem) -> Rect2:
	var box := item.covers()
	return Rect2(box.position + (item.get_parent() as PenLayer).position, box.size)


func _sort_in(item: BoardItem, box: Rect2) -> void:
	if item is BoardPose:
		if frame.has_point(box.get_center()):
			people.append(item)
		return
	if frame.intersects(box):
		scene.append(item)
	if item is BoardPicture:
		var role := (item as BoardPicture).role
		if role < 0 and not _fills(box, FILLS) or role == PicturePrompt.Role.CHARACTER:
			faces.append(item)


func _fills(box: Rect2, share: float) -> bool:
	return frame.intersection(box).get_area() >= frame.get_area() * share


## Each gets the nearest picture that is left.
func _cast_people() -> void:
	var free := faces.duplicate()
	for person: BoardPose in people:
		var place := _box_of(person).get_center()
		var nearest := INF
		var face: BoardPicture = null
		for one: BoardPicture in free:
			var box := _box_of(one)
			# One that lies in the frame, but not on the person, is part of the scene.
			if (not frame.intersects(box) or box.has_point(place)) and box.get_center().distance_to(place) < nearest:
				nearest = box.get_center().distance_to(place)
				face = one
		cast.append(face)
		free.erase(face)
	for face: BoardPicture in cast:
		scene.erase(face)


## The pictures in use, each once, in the order of the people.
func looks() -> Array[BoardPicture]:
	var found: Array[BoardPicture] = []
	for face: BoardPicture in cast:
		if face != null and face not in found:
			found.append(face)
	return found


## Is there something in the scene that has to be worked in: a drawing, a pasted picture?
func is_rough() -> bool:
	return not (scene.size() == 1 and scene[0] is BoardPicture and _fills(_box_of(scene[0]), FILLS_ALL))


func has_drawing() -> bool:
	return scene.any(func(item: BoardItem) -> bool: return item is not BoardPicture)


func is_empty() -> bool:
	return people.is_empty() and scene.is_empty()


## The images `BoardCamera.shoot_shot` makes of it, in the same order.
func kinds() -> Array[PictureSlot.Kind]:
	var found: Array[PictureSlot.Kind] = []
	if not scene.is_empty():
		found.append(PictureSlot.Kind.SCENE)
	if not looks().is_empty():
		found.append(PictureSlot.Kind.LOOKS)
	if not people.is_empty():
		found.append(PictureSlot.Kind.BONES)
	return found


## The part of a picture that is not its plain background; all of it when that is not plain.
static func without_plain_edges(image: Image) -> Rect2i:
	var small := image.duplicate() as Image
	var ratio := maxf(maxi(image.get_width(), image.get_height()) / 128.0, 1.0)
	small.resize(maxi(int(image.get_width() / ratio), 1), maxi(int(image.get_height() / ratio), 1), Image.INTERPOLATE_BILINEAR)
	var last := small.get_size() - Vector2i.ONE
	var plain := small.get_pixel(0, 0)
	for corner: Vector2i in [Vector2i(last.x, 0), Vector2i(0, last.y), last]:
		if _differ(small.get_pixelv(corner), plain):
			return Rect2i(Vector2i.ZERO, image.get_size())
	var found := Rect2i()
	for y: int in small.get_height():
		for x: int in small.get_width():
			if _differ(small.get_pixel(x, y), plain):
				found = found.merge(Rect2i(x, y, 1, 1)) if found.has_area() else Rect2i(x, y, 1, 1)
	if not found.has_area():
		return Rect2i(Vector2i.ZERO, image.get_size())
	found = found.grow(3)
	return Rect2i(Vector2i(Vector2(found.position) * ratio), Vector2i(Vector2(found.size) * ratio)).intersection(Rect2i(Vector2i.ZERO, image.get_size()))


static func _differ(a: Color, b: Color) -> bool:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b)) > 0.12
