extends Node2D
## The eyedropper: takes the colour one sees, whichever layers it comes from. While
## the pen is down it shows the colour beside the pen; lifting the pen takes it.

const ColorSampler = preload("color_sampler.gd")

const RADIUS: float = 26.0
const BESIDE: Vector2 = Vector2(0.0, -56.0)

var color: Color = Color.WHITE

var _picture: Image = null


## Uses one picture for the whole touch: the board does not change meanwhile.
func start(picture: Image, at: Vector2) -> void:
	_picture = picture
	visible = true
	look_at_place(at)


func look_at_place(at: Vector2) -> void:
	var pixel := Vector2i(at).clamp(Vector2i.ZERO, _picture.get_size() - Vector2i.ONE)
	color = Color(_picture.get_pixelv(pixel), 1.0)
	position = at
	queue_redraw()


func finish() -> Color:
	visible = false
	_picture = null
	return color


func is_busy() -> bool:
	return _picture != null


func _draw() -> void:
	var place := BESIDE if position.y > -BESIDE.y + RADIUS else -BESIDE
	draw_circle(place, RADIUS + 3.0, Color.BLACK)
	draw_circle(place, RADIUS + 2.0, Color.WHITE)
	draw_circle(place, RADIUS, color)
	draw_arc(Vector2.ZERO, 5.0, 0.0, TAU, 24, Color.BLACK, 3.0)
	draw_arc(Vector2.ZERO, 5.0, 0.0, TAU, 24, Color.WHITE, 1.0)
