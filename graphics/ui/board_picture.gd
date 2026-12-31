extends "board_item.gd"
## Pixels on the board: what is left of objects that were cut or smudged. Its colours
## are already multiplied by their alpha, as Godot's viewports give them.

const BoardArea = preload("board_area.gd")
const BoardPicture = preload("board_picture.gd")

const LOOK: Shader = preload("picture.gdshader")

static var _material: ShaderMaterial = null
## Every picture there is, also those only Undo still has.
static var all: Dictionary = {}

## Shared by copies, so it is only changed by `cut_out`, on a picture of its own.
var image: Image = null
var box: Rect2 = Rect2()
## What it shows, in words for the picture generator, and its `PicturePrompt.Role`, or -1.
var about: String = ""
var role: int = -1
## Which part of it AI may change: white there, otherwise see-through, stretched over its
## box. null for no mask. Never changed in place, because copies share it.
var mask: Image = null:
	set(value):
		mask = value
		_mask_texture = null
## The id of the picture that this is a change of, or 0.
var part_of: int = 0
## The mask of that picture this change was made with, to use it again; null for none.
var made_with: Image = null

## The board it is or was on.
var board_id: int = 0

var _texture: ImageTexture = null
var _mask_texture: ImageTexture = null


## Copies share the texture as well; `known` is one of this image that there already is.
static func make(of_image: Image, where: Rect2, known: ImageTexture = null) -> BoardPicture:
	var picture := BoardPicture.new()
	picture.image = of_image
	picture._texture = known if known != null else ImageTexture.create_from_image(of_image)
	picture.box = where
	return picture


## Without its empty edges; null when nothing is on it.
static func make_trimmed(of_image: Image, where: Rect2) -> BoardPicture:
	var used := of_image.get_used_rect()
	if not used.has_area():
		return null
	var unit := where.size / Vector2(of_image.get_size())
	return make(of_image.get_region(used), Rect2(where.position + Vector2(used.position) * unit, Vector2(used.size) * unit))


func _init() -> void:
	super()
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = LOOK
	material = _material
	all[self] = true


func _enter_tree() -> void:
	board_id = get_parent().get_parent().get_instance_id()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		all.erase(self)


func kind() -> String:
	return "picture"


func upright_box() -> Rect2:
	return box


func texture() -> Texture2D:
	return _texture


func mask_texture() -> Texture2D:
	if _mask_texture == null and mask != null:
		_mask_texture = ImageTexture.create_from_image(mask)
	return _mask_texture


## What the mask covers, on its layer.
func mask_bounds() -> Rect2:
	var used := mask.get_used_rect()
	var scale := box.size / Vector2(mask.get_size())
	return turn() * Rect2(box.position + Vector2(used.position) * scale, Vector2(used.size) * scale)


## Board units for one of its pixels.
func unit() -> float:
	return box.size.x / image.get_width()


func is_at(place: Vector2, reach: float) -> bool:
	var here := when_upright(place)
	if not box.grow(reach).has_point(here):
		return false
	for way: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var pixel := Vector2i(((here + way * reach - box.position) / unit()).floor())
		if Rect2i(Vector2i.ZERO, image.get_size()).has_point(pixel) and image.get_pixelv(pixel).a > 0.1:
			return true
	return false


func copy(change: Transform2D, alpha: float) -> BoardItem:
	var other := BoardPicture.new()
	other.image = image
	other._texture = _texture
	other.box = changed_box(change, box)
	other.angle = angle + change.get_rotation()
	other.color = Color(color, color.a * alpha)
	other.about = about
	other.role = role
	other.mask = mask
	other.part_of = part_of
	other.made_with = made_with
	return other


## The same picture with pixels of its own, or with these, which lie just as its own do.
func own_copy(pixels: Image = image.duplicate()) -> BoardPicture:
	var other := make(pixels, box)
	other.angle = angle
	other.color = color
	other.about = about
	other.role = role
	other.mask = mask
	other.part_of = part_of
	other.made_with = made_with
	other.id = id
	return other


## A new picture of what these pixels show, just where they lie on this one, and without
## their empty edges.
func piece(pixels: Image) -> BoardPicture:
	var other := make_trimmed(pixels, box)
	other.box.position = turn() * other.box.get_center() - other.box.size * 0.5
	other.angle = angle
	other.color = color
	return other


## Rubs out what a round eraser touches between two places on its layer.
func rub_out(from: Vector2, to: Vector2, radius: float) -> void:
	var a := (when_upright(from) - box.position) / unit()
	var b := (when_upright(to) - box.position) / unit()
	# Not TRANSPARENT: that is white, which shows where colours are multiplied by their alpha.
	BoardArea.fill_way(image, a, b, radius / unit(), Color(0.0, 0.0, 0.0, 0.0))
	_texture.update(image)


func _draw() -> void:
	draw_texture_rect(_texture, box, false)


func _update_look() -> void:
	self_modulate.a = color.a * fade
