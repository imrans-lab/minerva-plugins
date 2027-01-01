extends VBoxContainer
## The advanced settings of the graphics editor v2 for the picture generator.

const PictureSettings = preload("picture_settings.gd")

## In the order of the list. The first knows only words.
enum Workflow { Z_TURBO, QWEN, FLEX }

const TOPICS: Array[String] = ["z_turbo_image_generate", "image_generation", "qwen_2511_flex"]
const STEPS: Array[int] = [9, 8, 4]
const DENOISE: Array[float] = [1.0, 1.0, 0.85]

## Of the picture made last.
var last_seed: int = -1:
	set(value):
		last_seed = value
		_same.disabled = value < 0
		_same.text = "Same as last" if value < 0 else "Same as last (%d)" % value

var _seed: LineEdit = LineEdit.new()
var _same: Button = Button.new()
var _steps: SpinBox = SpinBox.new()
var _denoise: SpinBox = SpinBox.new()
var _cfg: SpinBox = SpinBox.new()
var _negative: LineEdit = LineEdit.new()


func _init() -> void:
	_negative.placeholder_text = "blurry, dark, ugly, low quality"
	_negative.text_changed.connect(func(text: String) -> void:
		# At 1 the generator does not even look at these words.
		if text != "" and _cfg.value == 1.0:
			_cfg.value = 2.0)
	_add_row("Negative prompt:", [_negative], "What to leave out. It needs a Cfg above 1.")
	_set_range(_steps, 1.0, 20.0, 1.0, 4.0)
	_add_row("Steps:", [_steps], "More take longer and are seldom better")
	_set_range(_cfg, 1.0, 5.0, 0.25, 1.0)
	_add_row("Cfg:", [_cfg], "How strictly it follows the words. Above 1 it takes twice as long, and soon looks harsh.")
	_set_range(_denoise, 0.3, 1.0, 0.05, 1.0)
	_add_row("Denoise:", [_denoise], "For Edit with image 1 alone: 1 paints it anew, less starts from its old colours")
	_seed.placeholder_text = "By chance"
	_same.text = "Same as last"
	_same.disabled = true
	_same.focus_mode = FOCUS_NONE
	_same.pressed.connect(func() -> void: _seed.text = str(last_seed))
	_add_row("Seed:", [_seed, _same], "The same number with the same words and images gives nearly the same picture again")


func _add_row(title: String, parts: Array[Control], hint: String) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = title
	label.custom_minimum_size.x = 140.0
	row.add_child(label)
	for part: Control in parts:
		part.custom_minimum_size.y = 40.0
		part.tooltip_text = hint
		if part is not Button:
			part.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(part)
	add_child(row)


func _set_range(box: SpinBox, least: float, most: float, step: float, usual: float) -> void:
	box.min_value = least
	box.max_value = most
	box.step = step
	box.value = usual


func use_defaults_of(workflow: Workflow) -> void:
	_steps.value = STEPS[workflow]
	_denoise.value = DENOISE[workflow]


## For one request. It always has a seed, so that a picture can be made again.
func values(workflow: Workflow, starts_from_picture: bool) -> Dictionary:
	var number := _seed.text.strip_edges()
	var chosen := {"workflow": TOPICS[workflow], "steps": int(_steps.value), "cfg": _cfg.value, "negative_prompt": _negative.text.strip_edges(),
		"seed": number.to_int() if number.is_valid_int() and number.to_int() >= 0 else randi() >> 1}
	if starts_from_picture:
		chosen["denoise"] = _denoise.value
		chosen["use_empty_latent"] = _denoise.value == 1.0
	last_seed = chosen.seed
	return chosen
