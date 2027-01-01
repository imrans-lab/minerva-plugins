extends HBoxContainer
## The text controls in the bar, as in Word: font and letter size here, and bold, italic,
## underline and strikethrough in a box of their own, so that a narrow bar can part them. It shows the look it is given and says what was pressed.

const StepButtons = preload("step_buttons.gd")
const TextBar = preload("text_bar.gd")
const TextLook = preload("text_look.gd")

signal font_picked(font_name: String)
signal style_toggled(property: String, on: bool)
signal size_stepped(factor: float)
signal usual_size_wanted

const STEP: float = 1.2
const STYLES: Dictionary[String, String] = {
	"bold": "B", "italic": "I", "underline": "U", "strikethrough": "S"}
const LIST_HEIGHT: int = 600

var sizes: StepButtons = StepButtons.new()

var _fonts: OptionButton = OptionButton.new()
var _styles: Dictionary[String, Button] = {}


func _ready() -> void:
	_fonts.custom_minimum_size = Vector2(92.0, 44.0)
	_fonts.fit_to_longest_item = false
	_fonts.clip_text = true
	_fonts.focus_mode = FOCUS_NONE
	_fonts.tooltip_text = "Font"
	_fonts.add_item(TextLook.HAND)
	for font_name: String in TextLook.GENERIC:
		_fonts.add_item(font_name)
	_fonts.add_separator("On this computer")
	var others := Array(OS.get_system_fonts())
	others.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	for font_name: String in others:
		_fonts.add_item(font_name)
	_fonts.get_popup().max_size.y = LIST_HEIGHT
	_fonts.item_selected.connect(func(at: int) -> void: font_picked.emit(_fonts.get_item_text(at)))
	add_child(_fonts)
	# In one box, so that a narrow bar cannot part them.
	var size_box := HBoxContainer.new()
	size_box.add_theme_constant_override("separation", 0)
	add_child(size_box)
	var letter := _add_button("A", "Usual letter size")
	letter.add_theme_font_size_override("font_size", 22)
	letter.pressed.connect(usual_size_wanted.emit)
	letter.reparent(size_box)
	sizes.what = "letters"
	sizes.stepped.connect(func(way: int) -> void: size_stepped.emit(pow(STEP, way)))
	size_box.add_child(sizes)


func fill(styles: BoxContainer) -> void:
	for property: String in STYLES:
		var button := _add_button(STYLES[property], property.capitalize())
		button.reparent(styles)
		button.toggle_mode = true
		button.toggled.connect(func(on: bool) -> void: style_toggled.emit(property, on))
		_styles[property] = button
		var look := TextLook.new().with("font_name", "Plain").with(property, true)
		button.add_theme_font_override("font", look.font())
		button.draw.connect(_draw_lines.bind(button, look))


func show_look(look: TextLook) -> void:
	for property: String in _styles:
		_styles[property].set_pressed_no_signal(look.get(property))
	for i: int in _fonts.item_count:
		if _fonts.get_item_text(i) == look.font_name:
			_fonts.select(i)
			return


func _add_button(title: String, tip: String) -> Button:
	var button := Button.new()
	button.text = title
	button.tooltip_text = tip
	button.custom_minimum_size = Vector2(40.0, 44.0)
	button.focus_mode = FOCUS_NONE
	add_child(button)
	return button


## The line under the U and through the S.
func _draw_lines(button: Button, look: TextLook) -> void:
	var size_here := button.get_theme_font_size("font_size")
	var letter := look.font().get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_here)
	var start := (button.size - letter) * 0.5
	for line: Vector2 in look.lines():
		button.draw_rect(Rect2(start.x - 1.0, start.y + line.x * size_here, letter.x + 2.0, 1.5),
			button.get_theme_color("font_color"))
