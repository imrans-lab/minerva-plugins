extends ColorPickerButton
## A colour button that shows what it colours: the line, the inside or the text of a
## shape. The one used last has a mark; the eyedropper colours that.

const ColorSwatch = preload("color_swatch.gd")
const LayerOutline = preload("layer_outline.gd")

enum Kind { ALL, LINE, INSIDE, TEXT }

var kind: Kind = Kind.ALL:
	set(value):
		kind = value
		queue_redraw()
var is_marked: bool = false:
	set(value):
		is_marked = value
		queue_redraw()


func _draw() -> void:
	var dark := Color("2b2b2b")
	var on_top := dark if color.get_luminance() > 0.5 or color.a < 0.5 else Color.WHITE
	if kind == Kind.LINE:
		draw_rect(Rect2(Vector2.ZERO, size).grow(-13.0), dark)
	elif kind == Kind.TEXT:
		var letter := ThemeDB.fallback_font.get_string_size("A", HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
		draw_string(ThemeDB.fallback_font, Vector2((size.x - letter.x) * 0.5, size.y * 0.5 + 9.0), "A", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, on_top)
	if is_marked:
		draw_rect(Rect2(6.0, size.y - 3.0, size.x - 12.0, 3.0), LayerOutline.CHOSEN)
