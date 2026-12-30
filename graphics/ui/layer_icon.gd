extends Button
## An on/off button drawn as an eye or a padlock.

const LayerIcon = preload("layer_icon.gd")

enum Kind { EYE, LOCK }

var kind: Kind = Kind.EYE


func _init(of_kind: Kind, on: bool) -> void:
	kind = of_kind
	toggle_mode = true
	button_pressed = on
	flat = true
	focus_mode = FOCUS_NONE
	custom_minimum_size = Vector2(40.0, 44.0)
	tooltip_text = "Show or hide" if kind == Kind.EYE else "Lock or unlock"
	toggled.connect(func(_on: bool) -> void: queue_redraw())


func _draw() -> void:
	var middle := size * 0.5
	var ink := Color(1, 1, 1, 0.9) if button_pressed else Color(1, 1, 1, 0.25)
	if kind == Kind.EYE:
		draw_arc(middle + Vector2(0, 9), 14.0, -PI * 0.82, -PI * 0.18, 16, ink, 2.0, true)
		draw_arc(middle - Vector2(0, 9), 14.0, PI * 0.18, PI * 0.82, 16, ink, 2.0, true)
		if button_pressed:
			draw_circle(middle, 4.0, ink)
	else:
		draw_rect(Rect2(middle + Vector2(-8, -1), Vector2(16, 11)), ink)
		var open := 0.0 if button_pressed else 5.0
		draw_arc(middle + Vector2(open, -2), 5.5, -PI, 0.0, 12, ink, 2.0, true)
