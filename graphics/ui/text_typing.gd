extends TextEdit
## Typing straight on the board: only the letters and a caret, no box and no dialog.
## It looks exactly like the finished text.

const BoardFigure = preload("board_figure.gd")
const BoardItem = preload("board_item.gd")
const LayerOutline = preload("layer_outline.gd")
const TextLook = preload("text_look.gd")
const TextTyping = preload("text_typing.gd")

signal finished(typed: String)

## The text being changed, or null for a new one.
var item: BoardItem = null
## Keeps the text around `at`, for one inside a shape.
var centred: bool = false
## Where the text begins, or its middle, on its layer, and its letter size there.
var at: Vector2 = Vector2.ZERO
var letters: float = 28.0
var ink: Color = Color.WHITE:
	set(value):
		ink = value
		_color_letters()
var look: TextLook = TextLook.new():
	set(value):
		look = value
		add_theme_font_override("font", value.font())
		queue_redraw()


var _selects_from: Vector2i = Vector2i.ZERO


func _init() -> void:
	for state: String in ["normal", "focus", "read_only"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	text_changed.connect(queue_redraw)
	add_theme_constant_override("line_spacing", 0)
	add_theme_constant_override("caret_width", 2)
	scroll_fit_content_height = true
	scroll_fit_content_width = true
	context_menu_enabled = false
	caret_blink = true
	# They would show while the field grows.
	for bar: ScrollBar in [get_h_scroll_bar(), get_v_scroll_bar()]:
		bar.modulate = Color.TRANSPARENT
		bar.mouse_filter = MOUSE_FILTER_IGNORE
	visible = false


## TextEdit cannot centre its lines, so in a shape it only edits, and `_draw` shows them.
func _color_letters() -> void:
	var shown := Color.TRANSPARENT if centred else ink
	for part: String in ["font_color", "caret_color", "font_outline_color", "font_selected_color"]:
		add_theme_color_override(part, shown)
	add_theme_color_override("selection_color", Color.TRANSPARENT if centred else Color(LayerOutline.CHOSEN, 0.5))
	queue_redraw()


func _process(_delta: float) -> void:
	if visible and centred:
		queue_redraw() # The caret blinks.


## The text as it is shown, with the same number of characters.
func _laid() -> String:
	return (item as BoardFigure).laid(text, letters, look) if centred else text


func start(of_item: BoardItem, where: Vector2, letter_size: float, in_color: Color, in_look: TextLook) -> void:
	item = of_item
	centred = item is BoardFigure
	scroll_fit_content_height = not centred
	scroll_fit_content_width = not centred
	rotation = item.angle if item != null else 0.0
	at = where
	letters = letter_size
	ink = in_color
	look = in_look
	text = item.get("text") if item != null else ""
	clear_undo_history()
	visible = true
	grab_focus()
	deselect()
	set_caret_line(get_line_count() - 1)
	set_caret_column(get_line(get_line_count() - 1).length())


func finish() -> void:
	if visible:
		visible = false
		finished.emit(text.strip_edges(false, true))


## Keeps the letters on their place of the board while it is moved or zoomed.
func follow(to_screen: Transform2D) -> void:
	var on_screen := letters * to_screen.get_scale().x
	add_theme_font_size_override("font_size", maxi(roundi(on_screen), 1))
	add_theme_constant_override("outline_size", look.outline(on_screen))
	if centred:
		custom_minimum_size = Vector2.ZERO
		size = (look.size_of(_laid()) * on_screen).max(Vector2.ONE * on_screen)
	else:
		reset_size()
	# It is turned around its middle or its first letter.
	pivot_offset = size * 0.5 if centred else Vector2.ZERO
	position = to_screen * at - pivot_offset


## Underlines and strikes through what is typed; TextEdit draws only the letters.
func _draw() -> void:
	if centred:
		_draw_centred()
		return
	var letters_here := get_theme_font_size("font_size")
	for i: int in get_line_count():
		var width := look.font().get_string_size(get_line(i), HORIZONTAL_ALIGNMENT_LEFT, -1, letters_here).x
		for line: Vector2 in look.lines():
			draw_rect(Rect2(0.0, i * get_line_height() + line.x * letters_here, width, line.y * letters_here), ink)


func _draw_centred() -> void:
	var on_screen := get_theme_font_size("font_size")
	var scale_there := Vector2.ONE * on_screen / TextLook.LAYOUT_SIZE
	var shown := _laid()
	var high := look.size_of("").y * on_screen
	var top := (size.y - look.size_of(shown).y * on_screen) * 0.5
	if has_selection():
		var from := _number_of(get_selection_from_line(), get_selection_from_column())
		var to := _number_of(get_selection_to_line(), get_selection_to_column())
		var begin := 0
		for row: String in shown.split("\n"):
			var a := clampi(from - begin, 0, row.length())
			var b := clampi(to - begin, 0, row.length())
			if b > a:
				var left := _left_of(row) + look.size_of(row.left(a)).x * on_screen
				draw_rect(Rect2(left, top + shown.left(begin).count("\n") * high, look.size_of(row.substr(a, b - a)).x * on_screen, high),
					Color(LayerOutline.CHOSEN, 0.5))
			begin += row.length() + 1
	draw_set_transform(Vector2((size.x - look.size_of(shown).x * on_screen) * 0.5, top), 0.0, scale_there)
	look.draw_text(self, shown, true, ink)
	draw_set_transform(Vector2.ZERO)
	if has_focus() and Time.get_ticks_msec() % 1100 < 650:
		var number := _number_of(get_caret_line(), get_caret_column())
		var before := shown.left(number)
		var row := shown.split("\n")[before.count("\n")]
		var x := _left_of(row) + look.size_of(before.get_slice("\n", before.count("\n"))).x * on_screen
		draw_rect(Rect2(x - 1.0, top + before.count("\n") * high, 2.0, high), ink)


func _left_of(row: String) -> float:
	return (size.x - look.size_of(row).x * get_theme_font_size("font_size")) * 0.5


## Which character of the whole text this is.
func _number_of(line: int, column: int) -> int:
	var number := column
	for i: int in line:
		number += get_line(i).length() + 1
	return number


## The character boundary nearest to a place on the shown, centred text.
func _number_at(place: Vector2) -> int:
	var on_screen := get_theme_font_size("font_size")
	var shown := _laid()
	var rows := shown.split("\n")
	var top := (size.y - look.size_of(shown).y * on_screen) * 0.5
	var which := clampi(floori((place.y - top) / (look.size_of("").y * on_screen)), 0, rows.size() - 1)
	var number := 0
	for i: int in which:
		number += rows[i].length() + 1
	var nearest := INF
	var found := 0
	for i: int in rows[which].length() + 1:
		var off := absf(_left_of(rows[which]) + look.size_of(rows[which].left(i)).x * on_screen - place.x)
		if off < nearest:
			nearest = off
			found = i
	return number + found


func _line_and_column(number: int) -> Vector2i:
	var before := text.left(number)
	var line := before.count("\n")
	return Vector2i(line, before.length() - before.rfind("\n") - 1)


func _gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if centred and mouse != null and (mouse.button_mask & MOUSE_BUTTON_MASK_LEFT or mouse is InputEventMouseButton):
		accept_event()
		var button := mouse as InputEventMouseButton
		if button != null and (not button.pressed or button.button_index != MOUSE_BUTTON_LEFT):
			return
		var there := _line_and_column(_number_at(mouse.position))
		if button != null:
			deselect()
			if button.double_click:
				select_all()
				return
			_selects_from = there
			grab_focus()
		set_caret_line(there.x)
		set_caret_column(there.y)
		if button == null and there != _selects_from:
			select(_selects_from.x, _selects_from.y, there.x, there.y)
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		finish()
