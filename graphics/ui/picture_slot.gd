extends RefCounted
## One of the numbered images for the picture generator, as in the graphics editor v2. It
## remembers what it shows, not how that looked: when it is sent it is as on the board.

const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardPose = preload("board_pose.gd")
const BoardShot = preload("board_shot.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PictureSlot = preload("picture_slot.gd")

## The last three are parts of a shot frame, see `ShotContent`.
enum Kind { FILE, THINGS, PEOPLE, SCENE, LOOKS, BONES }

const NAMES: Array[String] = ["File", "From the board", "Pose", "Scene in the frame", "Characters", "Poses in the frame"]

var kind: Kind = Kind.THINGS
## Of a FILE.
var image: Image = null
var ids: Array[int] = []
var thumbnail: Texture2D = null


static func of_kind(new_kind: Kind) -> PictureSlot:
	var slot := PictureSlot.new()
	slot.kind = new_kind
	return slot


static func of_file(picture: Image) -> PictureSlot:
	var slot := of_kind(Kind.FILE)
	slot.image = picture
	return slot


## People alone are a pose; among other things they are left out.
static func of_items(items: Array[BoardItem]) -> PictureSlot:
	var others := items.filter(func(item: BoardItem) -> bool: return item is not BoardPose and item is not BoardShot)
	var slot := of_kind(Kind.THINGS if not others.is_empty() else Kind.PEOPLE)
	slot.ids.assign((others if not others.is_empty() else items).map(func(item: BoardItem) -> int: return item.id))
	return slot


func is_of_shot() -> bool:
	return kind >= Kind.SCENE


func gives_pose() -> bool:
	return kind == Kind.PEOPLE or kind == Kind.BONES


## What it shows of the board. People are from left to right, as the words name them.
func items(board: PenBoard) -> Array[BoardItem]:
	var found: Array[BoardItem] = []
	for id: int in ids:
		var item := board.find(id)
		if item != null:
			found.append(item)
	if kind == Kind.PEOPLE:
		found.sort_custom(func(a: BoardItem, b: BoardItem) -> bool: return _box_of(a).get_center().x < _box_of(b).get_center().x)
	return found


func box(board: PenBoard) -> Rect2:
	var all := Rect2()
	for item: BoardItem in items(board):
		all = _box_of(item) if not all.has_area() else all.merge(_box_of(item))
	return all


static func _box_of(item: BoardItem) -> Rect2:
	return Rect2(item.covers().position + (item.get_parent() as PenLayer).position, item.covers().size)


func has_drawing(board: PenBoard) -> bool:
	return items(board).any(func(item: BoardItem) -> bool: return item is not BoardPicture)


## FILE, THINGS or PEOPLE as the square the generator wants: with paper around it, or
## when it is `whole` squeezed, for an answer that gets the old shape again.
func shoot(camera: BoardCamera, board: PenBoard, whole: bool, part: Rect2 = Rect2()) -> Image:
	var pixels := Vector2i.ONE * BoardCamera.POSE_PIXELS
	var picture: Image = null
	if kind == Kind.PEOPLE:
		var people: Array[BoardPose] = []
		people.assign(items(board))
		return await camera.shoot_poses(people)
	if kind == Kind.FILE:
		var size := image.get_size()
		var side := size if whole else Vector2i.ONE * maxi(size.x, size.y)
		picture = Image.create(side.x, side.y, false, Image.FORMAT_RGBA8)
		picture.fill(BoardCamera.PAPER)
		picture.blend_rect(image, Rect2i(Vector2i.ZERO, size), (side - size) / 2)
		picture.resize(pixels.x, pixels.y, Image.INTERPOLATE_LANCZOS)
	else:
		if not part.has_area():
			part = box(board)
			if not whole:
				var side := maxf(part.size.x, part.size.y)
				part = Rect2(part.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side)
		# Drawings are made on the dark board, so its colour goes with them.
		var paper: Color = RenderingServer.get_default_clear_color() if has_drawing(board) else BoardCamera.PAPER
		picture = await camera.shoot_on(items(board), part, pixels, paper)
	picture.convert(Image.FORMAT_RGB8)
	return picture
