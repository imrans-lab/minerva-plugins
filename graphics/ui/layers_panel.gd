extends PanelContainer
## The list of layers, front layer first. Everything works with a pen alone.

const LayerIcon = preload("layer_icon.gd")
const LayersPanel = preload("layers_panel.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")

## A press that moves further than this drags the layer to another place.
const DRAG_STARTS: float = 8.0
const CHOSEN: Color = Color(0.25, 0.4, 0.7, 0.9)
const PLAIN: Color = Color(0.0, 0.0, 0.0, 0.25)
const DROP: Color = Color(0.9, 0.6, 0.2, 0.9)

var _board: PenBoard = null
var _pressed_at: float = 0.0
var _dragging: bool = false

@onready var _rows: VBoxContainer = %LayerRows
## How high the panel may be. The rows of the layers scroll, the buttons stay in reach.
var room: float = 600.0:
	set(value):
		room = value
		_fit_rows()

@onready var _opacity: HSlider = %Opacity
@onready var _opacity_text: Label = %OpacityText


func use(board: PenBoard) -> void:
	_board = board
	_board.layers_changed.connect(_rebuild)
	_opacity.drag_started.connect(_board.begin_action)
	_opacity.drag_ended.connect(func(_changed: bool) -> void: _board.end_action())
	_opacity.value_changed.connect(_on_opacity_changed)
	%NewLayer.pressed.connect(_board.add_layer)
	%DuplicateLayer.pressed.connect(_board.duplicate_layer)
	%RemoveLayer.pressed.connect(_board.remove_layer)
	%MergeDown.pressed.connect(_board.merge_down)
	_rebuild()


func _rebuild() -> void:
	for row: Node in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	for i: int in range(_board.get_child_count() - 1, -1, -1):
		_rows.add_child(_make_row(_board.get_child(i)))
	_opacity.set_value_no_signal(_board.active.opacity * 100.0)
	_fit_rows.call_deferred()
	_opacity_text.text = "Opacity %d%%" % roundi(_board.active.opacity * 100.0)


func _fit_rows() -> void:
	var scroll := _rows.get_parent() as ScrollContainer
	var others := get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
	scroll.custom_minimum_size.y = clampf(room - others, 48.0, maxf(_rows.get_combined_minimum_size().y, 48.0))
	offset_bottom = offset_top # Not `reset_size`: that pins the sideways place, which is still the old one.


func _make_row(layer: PenLayer) -> PanelContainer:
	var row := PanelContainer.new()
	_paint(row, CHOSEN if layer == _board.active else PLAIN)
	var cells := HBoxContainer.new()
	var tint := ColorRect.new()
	tint.color = layer.tint
	tint.custom_minimum_size = Vector2(6.0, 44.0)
	var eye := LayerIcon.new(LayerIcon.Kind.EYE, layer.visible)
	eye.toggled.connect(func(on: bool) -> void:
		layer.visible = on
		_board.changed.emit())
	var lock := LayerIcon.new(LayerIcon.Kind.LOCK, layer.locked)
	lock.toggled.connect(func(on: bool) -> void:
		layer.locked = on
		_board.changed.emit())
	var title := Label.new()
	title.text = layer.title
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.clip_text = true
	title.mouse_filter = MOUSE_FILTER_STOP
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.custom_minimum_size = Vector2(140.0, 44.0)
	title.gui_input.connect(_on_title_input.bind(layer, title))
	for cell: Control in [tint, eye, lock, title]:
		cells.add_child(cell)
	row.add_child(cells)
	return row


## Tap chooses, double tap renames, drag reorders.
func _on_title_input(event: InputEvent, layer: PenLayer, title: Label) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var y := title.global_position.y + mouse.position.y
	var button := mouse as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.double_click:
			_start_rename(layer, title)
		elif button.pressed:
			_pressed_at = y
			_dragging = false
		elif _dragging:
			_dragging = false
			_board.reorder(layer, _board.get_child_count() - 1 - _row_at(y))
		elif layer != _board.active:
			_board.choose(layer)
	elif button == null and mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_dragging = _dragging or absf(y - _pressed_at) > DRAG_STARTS
		if _dragging:
			for i: int in _rows.get_child_count():
				var chosen := _board.get_child(_board.get_child_count() - 1 - i) == _board.active
				_paint(_rows.get_child(i), DROP if i == _row_at(y) else CHOSEN if chosen else PLAIN)


func _row_at(y: float) -> int:
	for i: int in _rows.get_child_count():
		if y < (_rows.get_child(i) as Control).get_global_rect().end.y:
			return i
	return _rows.get_child_count() - 1


func _start_rename(layer: PenLayer, title: Label) -> void:
	var edit := LineEdit.new()
	edit.text = layer.title
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	title.hide()
	title.get_parent().add_child(edit)
	edit.grab_focus()
	edit.select_all()
	edit.text_submitted.connect(func(_text: String) -> void: edit.release_focus())
	edit.focus_exited.connect(func() -> void:
		if edit.text.strip_edges().is_empty():
			_rebuild()
		else:
			_board.rename(layer, edit.text.strip_edges()), CONNECT_DEFERRED | CONNECT_ONE_SHOT)


func _on_opacity_changed(value: float) -> void:
	_board.active.opacity = value / 100.0
	_opacity_text.text = "Opacity %d%%" % roundi(value)


func _paint(row: PanelContainer, color: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	row.add_theme_stylebox_override("panel", box)
