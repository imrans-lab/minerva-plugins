extends Node2D
## Where the picture that is being made will be.

const WaitingFrame = preload("waiting_frame.gd")

const TINT: Color = Color("8f8af5")

## On the board.
var box: Rect2 = Rect2()
var text: String = ""


func show_at(to_screen: Transform2D, says: String) -> void:
	visible = true
	transform = to_screen
	if says != text:
		text = says
	queue_redraw()


func _draw() -> void:
	draw_rect(box, Color(TINT, 0.12))
	var pixel := 1.0 / maxf(transform.get_scale().x, 0.0001)
	var corners: Array[Vector2] = [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]
	for i: int in 4:
		draw_dashed_line(corners[i], corners[(i + 1) % 4], TINT, 2.0 * pixel, 10.0 * pixel)
	draw_set_transform(box.get_center(), 0.0, Vector2.ONE * pixel)
	var wide := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	draw_string(ThemeDB.fallback_font, Vector2(-wide * 0.5, 6.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
