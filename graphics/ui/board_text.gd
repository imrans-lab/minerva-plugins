extends "board_item.gd"
## Text on the board. Its letters are drawn from outlines, so they stay sharp.

const BoardCamera = preload("board_camera.gd")
const BoardText = preload("board_text.gd")
const TextLook = preload("text_look.gd")

const LAYOUT_SIZE: int = TextLook.LAYOUT_SIZE

var text: String = ""
## Top left corner on the layer.
var at: Vector2 = Vector2.ZERO
## Letter size in board units.
var letters: float = 28.0
var look: TextLook = TextLook.new()


## Draws the letters, so that see-through ones can fade as one.
var _shown: Node2D = Node2D.new()


func _init() -> void:
	super()
	add_to_group("attachable")
	add_child(_shown)
	_shown.visibility_layer = BoardCamera.SEEN | BoardCamera.FOR_CAMERA
	_shown.draw.connect(_draw_letters)


func _draws_with_children() -> bool:
	return true


static func make(of_text: String, where: Vector2, letter_size: float, in_color: Color, in_look: TextLook) -> BoardText:
	var item := BoardText.new()
	item.text = of_text
	item.at = where
	item.letters = letter_size
	item.color = in_color
	item.look = in_look
	return item


func is_like(other: BoardText) -> bool:
	return (text == other.text and letters == other.letters and color == other.color and look == other.look)


func kind() -> String:
	return "text"


func upright_box() -> Rect2:
	return Rect2(at, look.size_of(text) * letters)


func is_at(place: Vector2, reach: float) -> bool:
	return upright_box().grow(reach).has_point(when_upright(place))


func copy(change: Transform2D, alpha: float) -> BoardItem:
	var other := make(text, changed_box(change, upright_box()).position, letters * change.get_scale().x,
		Color(color, color.a * alpha), look)
	other.angle = angle + change.get_rotation()
	return other


## Its first letter stays where it is, also when it is turned and gets longer.
func with(changes: Dictionary) -> BoardItem:
	var other := super(changes) as BoardText
	other.at += turn() * at - other.turn() * other.at
	return other


func _draw_letters() -> void:
	_shown.draw_set_transform(at, 0.0, Vector2.ONE * letters / LAYOUT_SIZE)
	look.draw_text(_shown, text, false)
