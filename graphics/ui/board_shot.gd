extends "board_item.gd"
## A frame on the board for the picture generator, like a camera: what is in it is the
## layout of the picture. It is seen by the person only, never in a picture, and it is
## taken by its edge, so that everything inside stays within reach.

const BoardShot = preload("board_shot.gd")
const PenLayer = preload("layer.gd")
const PicturePanel = preload("picture_panel.gd")

const TINT: Color = Color("f5a524")
## Seen on the screen, but by no `BoardCamera`.
const ON_SCREEN_ONLY: int = 4
## On the screen.
const LETTERS: int = 16
const LABEL: Vector2 = Vector2(110.0, 28.0)

var box: Rect2 = Rect2():
	set(value):
		box = value
		queue_redraw()
## Board units for one pixel of the screen.
var _pixel: float = 1.0


func _init() -> void:
	super()
	visibility_layer = ON_SCREEN_ONLY
	z_index = 1
	add_to_group("shots")


func _process(_delta: float) -> void:
	var pixel := 1.0 / maxf(get_global_transform_with_canvas().get_scale().x, 0.00001)
	if not is_equal_approx(pixel, _pixel):
		_pixel = pixel
		queue_redraw()


## Which of `PicturePanel.SIZES` it has.
func shape() -> int:
	return shape_of(box.size)


static func shape_of(size: Vector2) -> int:
	return 1 if size.x > size.y * 1.25 else 2 if size.y > size.x * 1.25 else 0


## The largest frame of this shape in the middle of a part of the board.
static func fitted(part: Rect2, of_shape: int) -> Rect2:
	var size := Vector2(PicturePanel.SIZES[of_shape])
	size *= minf(part.size.x / size.x, part.size.y / size.y)
	return Rect2(part.get_center() - size * 0.5, size)


## On the board.
func frame() -> Rect2:
	return Rect2(box.position + (get_parent() as PenLayer).position, box.size)


func kind() -> String:
	return "shot frame"


func is_ink() -> bool:
	return false


func upright_box() -> Rect2:
	return box


func is_at(place: Vector2, reach: float) -> bool:
	return (box.grow(reach).has_point(place) and not box.grow(-reach).has_point(place)
		or Rect2(box.position - Vector2(0.0, LABEL.y * _pixel), LABEL * _pixel).has_point(place))


## The eraser leaves it alone.
func is_touched_by(_from: Vector2, _to: Vector2, _radius: float) -> bool:
	return false


## It is never turned: the pictures are upright.
func copy(change: Transform2D, _alpha: float) -> BoardItem:
	var other := BoardShot.new()
	other.box = changed_box(change, box)
	return other


func _update_look() -> void:
	pass


func _draw() -> void:
	draw_rect(box.grow(_pixel), Color(0.0, 0.0, 0.0, 0.5), false, 4.0 * _pixel)
	draw_rect(box.grow(_pixel), TINT, false, 2.0 * _pixel)
	draw_set_transform(box.position, 0.0, Vector2.ONE * _pixel)
	var place := Vector2(2.0, -8.0)
	var text: String = "Shot, " + (["square", "wide", "tall"][shape()] as String)
	draw_string_outline(ThemeDB.fallback_font, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTERS, 4, Color(0.0, 0.0, 0.0, 0.6))
	draw_string(ThemeDB.fallback_font, place, text, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTERS, TINT)
