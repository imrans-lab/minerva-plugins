extends VBoxContainer
## A plus above a minus, each half as high as the bar, to stand beside an icon as in
## the graphics editor v2.

const StepButtons = preload("step_buttons.gd")

## More: 1, less: -1.
signal stepped(way: int)

const HALF: Vector2 = Vector2(28.0, 22.0)
const ARM: float = 5.0
const HOLD_SECONDS: float = 0.4
const REPEAT_SECONDS: float = 0.08

## Goes on stepping while held.
@export var repeats: bool = false
@export var what: String = ""

var more: Button = null
var less: Button = null

var _timer: Timer = Timer.new()
var _held: int = 0


func _ready() -> void:
	add_theme_constant_override("separation", 0)
	add_child(_timer, false, INTERNAL_MODE_BACK)
	_timer.timeout.connect(_on_held)
	more = _add_half(1, "Larger " + what)
	less = _add_half(-1, "Smaller " + what)
	visibility_changed.connect(_timer.stop)


func _add_half(way: int, tip: String) -> Button:
	var button := Button.new()
	button.custom_minimum_size = HALF
	button.focus_mode = FOCUS_NONE
	button.tooltip_text = tip
	button.button_down.connect(_on_down.bind(way))
	button.button_up.connect(_timer.stop)
	button.draw.connect(_draw_sign.bind(button, way))
	add_child(button)
	return button


func _on_down(way: int) -> void:
	_held = way
	stepped.emit(way)
	if repeats:
		_timer.start(HOLD_SECONDS)


func _on_held() -> void:
	stepped.emit(_held)
	_timer.start(REPEAT_SECONDS)


func _draw_sign(button: Button, way: int) -> void:
	var middle := button.size * 0.5
	var ink := button.get_theme_color("font_color")
	button.draw_line(middle - Vector2(ARM, 0.0), middle + Vector2(ARM, 0.0), ink, 2.0)
	if way > 0:
		button.draw_line(middle - Vector2(0.0, ARM), middle + Vector2(0.0, ARM), ink, 2.0)
