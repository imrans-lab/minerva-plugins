extends RefCounted
## The mouse pointer over the board for tools that choose a part: a small cross where the
## tool works, with the tool's icon beside it. Only one pointer shape of Minerva is used,
## and only while the mouse is over a board.

const SHAPE: Input.CursorShape = Input.CURSOR_CROSS
const CROSS: int = 13
const SIZE: Vector2i = Vector2i(37, 37)
const DARK: Color = Color(0.08, 0.08, 0.08)

static var _made: Dictionary = {}


## An arrow points by itself, so it gets no cross.
static func show_for(icon: Texture2D, is_arrow: bool) -> void:
	if icon not in _made:
		_made[icon] = ImageTexture.create_from_image(_draw(icon.get_image(), is_arrow))
	Input.set_custom_mouse_cursor(_made[icon], SHAPE, Vector2(3.0, 2.0) if is_arrow else Vector2.ONE * (CROSS / 2))


static func give_back() -> void:
	Input.set_custom_mouse_cursor(null, SHAPE)


static func _draw(icon: Image, is_arrow: bool) -> Image:
	var light := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	icon.convert(Image.FORMAT_RGBA8)
	icon.resize(24, 24, Image.INTERPOLATE_LANCZOS)
	light.blit_rect(icon, Rect2i(Vector2i.ZERO, icon.get_size()), Vector2i.ZERO if is_arrow else Vector2i(12, 12))
	if is_arrow:
		return light
	light.fill_rect(Rect2i(CROSS / 2, 1, 1, CROSS - 2), Color.WHITE)
	light.fill_rect(Rect2i(1, CROSS / 2, CROSS - 2, 1), Color.WHITE)
	# A dark rim, to be seen on a white picture as well.
	var dark := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	dark.fill(DARK)
	var both := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var all := Rect2i(Vector2i.ZERO, SIZE)
	for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		both.blend_rect_mask(dark, light, all, side)
	both.blend_rect(light, all, Vector2i.ZERO)
	return both
