extends Container
## One line of controls. A pane is often one narrow column, so what does not fit is
## behind a button at the end, which opens the rest over the board. The line itself
## never gets higher and nothing is ever cut off, however narrow the pane is.

const LINE: float = 44.0
const GAP: float = 4.0
## Where a control is while it is behind the button.
const AWAY: Vector2 = Vector2(-10000.0, 0.0)

var is_open: bool = false:
	set(value):
		if is_open != value:
			is_open = value
			queue_sort()

## This one always stands at the right end, and never goes behind the button.
var pinned: Control = null:
	set(value):
		pinned = value
		queue_sort()

var _more: Button = Button.new()
var _lines: int = 1


func _ready() -> void:
	_more.text = "⋮"
	_more.tooltip_text = "More"
	_more.toggle_mode = true
	_more.focus_mode = FOCUS_NONE
	_more.custom_minimum_size = Vector2(36.0, LINE)
	_more.toggled.connect(func(on: bool) -> void: is_open = on)
	add_child(_more, false, INTERNAL_MODE_BACK)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_arrange()


func _get_minimum_size() -> Vector2:
	return Vector2(0.0, _lines * (LINE + GAP) - GAP)


## How wide it is when everything is in one line.
func natural_width() -> float:
	var width := -GAP
	for control: Control in _shown():
		width += control.get_combined_minimum_size().x + GAP
	return maxf(width, 0.0) + _pinned_width()


func _pinned_width() -> float:
	return pinned.get_combined_minimum_size().x + GAP if pinned != null else 0.0


## Is this control one that a person sees now?
func has_in_reach(control: Control) -> bool:
	return control.visible and control.position.x >= 0.0


func _shown() -> Array[Control]:
	var controls: Array[Control] = []
	for child: Node in get_children():
		if child is Control and child != pinned and (child as Control).visible:
			controls.append(child)
	return controls


func _arrange() -> void:
	var controls := _shown()
	var fits := natural_width() <= size.x
	_more.visible = not fits
	if fits:
		is_open = false
	_more.set_pressed_no_signal(is_open)
	var end := size.x - _pinned_width()
	if pinned != null:
		fit_child_in_rect(pinned, Rect2(end + GAP, 0.0, pinned.get_combined_minimum_size().x, LINE))
	var first_room := end if fits else end - _more.custom_minimum_size.x - GAP
	var room := first_room
	var lines: Array[Array] = [[]]
	var at := 0.0
	for control: Control in controls:
		var width := control.get_combined_minimum_size().x
		if at > 0.0 and at + width > room:
			lines.append([])
			at = 0.0
			room = size.x
		lines[-1].append(control)
		at += width + GAP
	for i: int in lines.size():
		_place(lines[i], i, size.x if i > 0 else first_room)
	fit_child_in_rect(_more, Rect2(end - _more.custom_minimum_size.x, 0.0, _more.custom_minimum_size.x, LINE))
	var needed := lines.size() if is_open else 1
	if needed != _lines:
		_lines = needed
		update_minimum_size()


func _place(controls: Array, line: int, room: float) -> void:
	var left := room + GAP
	var wide := 0
	for control: Control in controls:
		left -= control.get_combined_minimum_size().x + GAP
		wide += 1 if control.size_flags_horizontal & SIZE_EXPAND else 0
	var at := 0.0
	for control: Control in controls:
		var width := control.get_combined_minimum_size().x
		if control.size_flags_horizontal & SIZE_EXPAND:
			width += maxf(left, 0.0) / wide
		width = minf(width, room)
		var place := Vector2(at, line * (LINE + GAP)) if line == 0 or is_open else AWAY
		fit_child_in_rect(control, Rect2(place, Vector2(width, LINE)))
		at += width + GAP
