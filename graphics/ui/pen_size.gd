extends VSlider
## How thick the pen draws at full pressure, with the vertical slider of the graphics
## editor v2. While it is dragged, a dot below it shows the real thickness.

const PenSize = preload("pen_size.gd")

const DISC: float = 40.0

var ink: Color = Color.WHITE

var _dragging: bool = false


func _ready() -> void:
	drag_started.connect(_show_dot.bind(true))
	drag_ended.connect(func(_changed: bool) -> void: _show_dot(false))
	value_changed.connect(func(_value: float) -> void: queue_redraw())


func _show_dot(on: bool) -> void:
	_dragging = on
	queue_redraw()


func _draw() -> void:
	if not _dragging:
		return
	var middle := Vector2(size.x * 0.5, size.y + DISC + 6.0)
	draw_circle(middle, DISC, Color("8f8af5"))
	draw_circle(middle, DISC - 1.5, Color("4d4d4d"))
	draw_circle(middle, value * 0.5, ink, true, -1.0, true)
	draw_string(ThemeDB.fallback_font, middle + Vector2(-DISC, DISC + 18.0), str(roundi(value)),
		HORIZONTAL_ALIGNMENT_CENTER, DISC * 2.0, 16)
