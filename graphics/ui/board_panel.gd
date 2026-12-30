extends MinervaPluginPanel
## The Graphics board in a tab of Minerva: an endless board with drawings, diagrams, text,
## bubbles, people and pictures on layers.
##
## The board lives in a SubViewport and is seen through a Camera2D. Events arrive on a
## Control fixed to the screen, not on a huge one on the board: large coordinates would
## round the pen's position when zoomed in.
##
## The size of this pane, never that of the window, decides how things are laid out.

const AreaInk = preload("area_ink.gd")
const AreaTool = preload("area_tool.gd")
const ArrowRoute = preload("arrow_route.gd")
const BoardArea = preload("board_area.gd")
const BoardArrow = preload("board_arrow.gd")
const BoardBubble = preload("board_bubble.gd")
const BoardCamera = preload("board_camera.gd")
const BoardFigure = preload("board_figure.gd")
const BoardFile = preload("board_file.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardPose = preload("board_pose.gd")
const BoardShape = preload("board_shape.gd")
const BoardShot = preload("board_shot.gd")
const BoardText = preload("board_text.gd")
const BoardView = preload("board_view.gd")
const ColorSwatch = preload("color_swatch.gd")
const EraserRing = preload("eraser_ring.gd")
const ExtendFrame = preload("extend_frame.gd")
const FigureTool = preload("figure_tool.gd")
const LayerOutline = preload("layer_outline.gd")
const MaskTool = preload("mask_tool.gd")
const ObjectCopies = preload("object_copies.gd")
const ObjectTool = preload("object_tool.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PenReader = preload("pen_reader.gd")
const PenSample = preload("pen_sample.gd")
const PenStroke = preload("stroke.gd")
const PictureMaker = preload("picture_maker.gd")
const PicturePanel = preload("picture_panel.gd")
const PicturePrompt = preload("picture_prompt.gd")
const PictureSlot = preload("picture_slot.gd")
const PoseBody = preload("pose_body.gd")
const SmudgeTool = preload("smudge_tool.gd")
const StrokeReport = preload("stroke_report.gd")
const TextLook = preload("text_look.gd")
const TextTyping = preload("text_typing.gd")
const TopicTree = preload("topic_tree.gd")

## Eraser radius on the screen, from a light to a full press.
const ERASER_SMALL: float = 6.0
const ERASER_LARGE: float = 30.0
## A press on a tool button that moves further than this is a drag, not a tap.
const DRAG_STARTS: float = 8.0
## Zoom per pixel dragged on the zoom button: doubles about every 70 pixels.
const ZOOM_PER_PIXEL: float = 0.01
## At most this many in a flattened picture, unless one in it has more. Undo keeps all of
## them, and has room for 16 of this size.
const FLAT_PIXELS: int = 2048 * 2048
## How near to ink the Move tool must point, on the screen.
const PICK_REACH: float = 10.0
## Ready-made colours in the picker.
const COLORS: Array[Color] = [Color("ffffff"), Color("202020"), Color("e5484d"), Color("f5a524"), Color("46a758"), Color("3e8ef7")]
## Panes from this width on start with the layers showing, and have room for the layers
## and the AI panel at once.
const WIDE: float = 860.0
const LAYERS_WIDTH: float = 300.0
const USUAL_LETTERS: float = 28.0
const ZOOM_STEP: float = 1.25
## A metre of a new person, as a share of the height of the view.
const PERSON_SHARE: float = 0.33
const ZOOM_SHOWN_SECONDS: float = 1.5
## A picture from elsewhere takes at most this share of the view.
const PICTURE_SHARE: float = 0.7
const GAP: float = 40.0
const PICTURE_KINDS: String = "*.png,*.jpg,*.jpeg,*.webp;Pictures"
enum FileDo { INSERT, EXPORT, COPY }

var _reader: PenReader = PenReader.new()
var _stroke: PenStroke = null
var _color: Color = COLORS[0]
## The layer that is being moved, and where on it the pen holds it.
var _moving: PenLayer = null
var _framing: BoardShot = null
var _move_from: Vector2 = Vector2.ZERO
var _objects: ObjectTool = null
## The tool in use; while the eyedropper is, the one it will give back.
var _tool: BaseButton = null
## The chosen objects' own colours while the picker is open.
var _picked: Color = Color.WHITE
var _colors_before: Dictionary = {}
var _typing: TextTyping = TextTyping.new()
## The press that ended the typing must not also draw.
var _ended_typing: bool = false
## Letter size on the screen, and the look, of the next text.
var _letters_on_screen: float = USUAL_LETTERS
var _thickness: float = PenStroke.USUAL_THICKNESS
var _figures: FigureTool = null
## The person being changed in the pose editor, or null for a new one.
var _posed: BoardPose = null
var _maker: PictureMaker = PictureMaker.new()
## The image of the AI panel that the next tap on the board fills, or the pose editor; or -1.
var _picking: int = -1
var _posing_image: int = -1
var _making_about: String = ""
var _making_role: int = -1
## While a part of a picture is being changed, its mask; the change comes only there, and
## only within `_making_within`, the picture. `_changing` has its id and where it was (`from`).
var _making_mask: Image = null
var _making_within: Image = null
var _changing: Dictionary = {}
## Pictures that came while something else was being done.
var _arrived: Array[BoardPicture] = []
## The plan of the `ExtendFrame` for the picture that is being made, with the ids of its
## `sources` and where the first of them was (`from`); empty for any other picture.
var _extending: Dictionary = {}
## The form each drawing tool draws; -1 is an arrow.
var _forms: Dictionary = {}
## Those of them that make speech bubbles.
var _bubbles: Array[Button] = []
## What each colour button colours, and which one was used last.
var _paints: Dictionary = {}
var _paint: String = "color"
var _move_was_on: bool = false
var _pictures: BoardCamera = BoardCamera.new()
var _is_flattening: bool = false
var _smudge: SmudgeTool = SmudgeTool.new()
var _inside: AreaInk = AreaInk.new()
var _copies: ObjectCopies = ObjectCopies.new()
var _area_ways: Dictionary = {}
var _mask_ways: Dictionary = {}
var _box_before_typing: Rect2 = Rect2()
var _look: TextLook = TextLook.new()
var _erasing: bool = false
var _erased_to: Vector2 = Vector2.ZERO
## The button that is dragging the board, or none.
var _pan_button: MouseButton = MOUSE_BUTTON_NONE
var _pan_from: Vector2 = Vector2.ZERO
## Dragging that began on a tool button.
var _button_from: Vector2 = Vector2.ZERO
var _button_dragged: bool = false
var _is_pressed: bool = false
var _last_at: Vector2 = Vector2.ZERO
var _tool_before: BaseButton = null
var _joined_before: bool = true
var _is_restoring: bool = false

@onready var _view: SubViewportContainer = %View
@onready var _camera: BoardView = %Camera
@onready var _board: PenBoard = %Layers
@onready var _outline: LayerOutline = %Outline
@onready var _ring: EraserRing = %Ring


func _ready() -> void:
	%LayersPanel.use(_board)
	%ShowLayers.toggled.connect(func(on: bool) -> void:
		%LayersPanel.visible = on
		if on and size.x < WIDE:
			%PicturePanel.visible = false)
	%PicturePanel.visibility_changed.connect(func() -> void:
		if %PicturePanel.visible and size.x < WIDE:
			%ShowLayers.button_pressed = false)
	resized.connect(_fit)
	%Bar.resized.connect(_fit)
	%Move.toggled.connect(func(_on: bool) -> void: _outline.visible = false)
	_objects = ObjectTool.new(_board, _outline, %Chosen, %Spots)
	_objects.edit_wanted.connect(_edit)
	_objects.chosen_changed.connect(func() -> void:
		_show_options())
	%TextBar.font_picked.connect(func(font_name: String) -> void: _set_look("font_name", font_name))
	%TextBar.style_toggled.connect(_set_look)
	%TextBar.size_stepped.connect(_step_size)
	%TextBar.usual_size_wanted.connect(_use_usual_size)
	%ZoomSteps.stepped.connect(func(way: int) -> void: _zoom(_view.size * 0.5, pow(ZOOM_STEP, way)))
	_figures = FigureTool.new(_board, _outline, %Spots)
	_figures.drawn.connect(_on_figure_drawn)
	_forms = {%Box: BoardShape.Form.BOX, %Ellipse: BoardShape.Form.ELLIPSE,
		%Diamond: BoardShape.Form.DIAMOND, %Cloud: BoardShape.Form.CLOUD,
		%Underline: BoardShape.Form.UNDERLINE, %Arrow: -1, %Speech: BoardShape.Form.ELLIPSE,
		%Thought: BoardShape.Form.CLOUD, %Shout: BoardShape.Form.BURST, %Caption: BoardShape.Form.BOX}
	_bubbles = [%Speech, %Thought, %Shout, %Caption]
	add_child(_pictures)
	_pictures.use(_board)
	add_child(_smudge)
	_smudge.use_board(_board, _pictures)
	_smudge.finished.connect(_on_smudged)
	%Area.use_board(_board, _pictures)
	%Area.area_changed.connect(_show_options)
	%Area.poured.connect(func(did_fill: bool, to_the_edge: bool) -> void:
		if not did_fill:
			_say_outside()
		elif to_the_edge:
			%Message.text = "Filled to the edge of the view. If something closed was meant, there is a gap in its line: Undo, close it, and fill again.")
	%Area.add_sibling(_inside)
	_inside.use_board(_board, _pictures, %Area)
	_inside.missed.connect(_say_outside)
	%Area.cut_out.connect(_on_cut_out)
	%Area.thing_chosen.connect(func() -> void:
		%Message.text = "The whole thing is chosen. Tap it again for one colour of it, or slide left or right for less or more.")
	_area_ways = {%Wand: AreaTool.Way.WAND, %BoxArea: AreaTool.Way.BOX, %Lasso: AreaTool.Way.LASSO,
		%BrushArea: AreaTool.Way.BRUSH}
	_mask_ways = {%MaskBrush: MaskTool.Way.BRUSH, %MaskBox: MaskTool.Way.BOX, %MaskLasso: MaskTool.Way.LASSO}
	%Masks.use_board(_board)
	%Masks.in_panel = func() -> BoardPicture:
		return %PicturePanel.masked_picture() if %PicturePanel.visible and %PicturePanel.uses_mask() else null
	%Masks.mask_changed.connect(_on_mask_changed)
	%Masks.missed.connect(func() -> void:
		%Message.text = "No picture is there. A mask belongs to a picture: draw it on one.")
	%ClearMask.pressed.connect(func() -> void: %Masks.clear())
	%UseMask.pressed.connect(_use_mask_again)
	%AsMask.pressed.connect(_use_area_as_mask)
	%AreaMode.item_selected.connect(func(mode: int) -> void: %Area.mode = mode as BoardArea.Mode)
	%CutOut.pressed.connect(func() -> void:
		if _can_change_area():
			%Area.take_out(true))
	%FillArea.pressed.connect(func() -> void:
		if _can_change_area():
			%Area.fill(_color))
	%PenSize.value_changed.connect(func(thickness: float) -> void:
		if _tool == %Smudge:
			_smudge.size = thickness
		elif _tool == %BrushArea:
			%Area.brush = thickness
		elif _tool == %MaskBrush:
			%Masks.brush = thickness
		elif _shows_figure():
			_figures.thickness = thickness
		else:
			_thickness = thickness)
	%Fill.toggled.connect(_on_fill_toggled)
	%Points.toggled.connect(func(on: bool) -> void:
		if on:
			%Spots.show_for(_objects.only(), BoardItem.NOWHERE)
		else:
			%Spots.visible = false)
	%Heads.item_selected.connect(_on_heads_selected)
	%Route.item_selected.connect(_on_route_selected)
	%Branch.pressed.connect(_add_branch)
	%InsertPicture.pressed.connect(_on_file_pressed.bind(FileDo.INSERT))
	%SavePicture.pressed.connect(_on_file_pressed.bind(FileDo.EXPORT))
	%CopyPicture.pressed.connect(_on_file_pressed.bind(FileDo.COPY))
	_board.changed.connect(func() -> void:
		if not _is_restoring:
			content_changed.emit())
	add_child(_maker)
	_maker.finished.connect(_on_picture_made)
	_maker.failed.connect(_on_picture_failed)
	%PicturePanel.board = _board
	%PicturePanel.camera = _pictures
	%PicturePanel.is_idle = _is_idle
	%PicturePanel.make_wanted.connect(_make_picture)
	%Flatten.pressed.connect(_flatten)
	%PicturePanel.shape_wanted.connect(_shape_shot)
	%PicturePanel.pick_wanted.connect(_start_picking)
	%PicturePanel.load_wanted.connect(func(index: int) -> void:
		_ask_where(PICTURE_KINDS, "", _load_image.bind(index), FileDialog.FILE_MODE_OPEN_FILE))
	%PicturePanel.pose_wanted.connect(_pose_image)
	%PicturePanel.mask_wanted.connect(_draw_mask)
	%PicturePanel.mask_unwanted.connect(func() -> void: %Masks.clear(%PicturePanel.masked_picture()))
	_board.changed.connect(%PicturePanel.follow)
	_board.changed.connect(func() -> void: %ClearMask.disabled = %Masks.to_clear() == null)
	%Extend.pressed.connect(func() -> void:
		if %ExtendFrame.visible:
			_extend()
		else:
			_open_extending())
	%ExtendWords.text_submitted.connect(func(_words: String) -> void: _extend())
	%ExtendCancel.pressed.connect(%ExtendFrame.close)
	%ExtendFrame.visibility_changed.connect(_show_options)
	%MakePicture.pressed.connect(_on_ai_pressed)
	%PictureFrom.pressed.connect(_use_for_picture)
	%Pose.pressed.connect(_edit_pose.bind(null))
	%EditPose.pressed.connect(func() -> void: _edit_pose(_objects.only()))
	%SavePose.pressed.connect(_save_poses)
	%PoseEditor.finished.connect(_on_pose_finished)
	%PoseEditor.visibility_changed.connect(func() -> void:
		if not %PoseEditor.visible:
			set_deferred("_posing_image", -1))
	%CopyOutline.pressed.connect(_copy_outline)
	%SaveOutline.pressed.connect(_save_outline)
	%Move.button_down.connect(func() -> void: _move_was_on = %Move.button_pressed)
	%Move.pressed.connect(func() -> void:
		if _move_was_on:
			%ToolMenu.go_back.call_deferred())
	%PenSize.drag_ended.connect(func(_changed: bool) -> void: _thicken_chosen())
	%TextBar.show_look(_look)
	%TextBar.fill(%TextStyles)
	%Remove.pressed.connect(_remove)
	_typing.finished.connect(_on_typing_finished)
	add_child(_typing)
	move_child(_typing, %Bar.get_index())
	%ToolMenu.use(%ToolList)
	_tool = %Pen
	%Pen.button_group.pressed.connect(_on_tool_pressed)
	_paints = {%Color: "color", %FillColor: "fill", %InkColor: "ink"}
	%FillColor.kind = ColorSwatch.Kind.INSIDE
	%InkColor.kind = ColorSwatch.Kind.TEXT
	for swatch: ColorSwatch in _paints:
		var picker := swatch.get_picker()
		picker.color_modes_visible = false
		picker.sampler_visible = false
		for color: Color in COLORS:
			picker.add_preset(color)
		swatch.pressed.connect(func() -> void:
			_paint = _paints[swatch]
			_show_look())
		swatch.color_changed.connect(_on_color_picked)
		swatch.popup_closed.connect(_on_picker_closed)
	%SelectAll.pressed.connect(_select_all)
	%Deselect.pressed.connect(_choose_nothing)
	%Invert.pressed.connect(_invert_selection)
	# In a narrow pane the list would cover most of the board.
	%ShowLayers.button_pressed = size.x > WIDE
	_fit()


## Lays everything out for this pane. Only the top edges of the lists are set: setting
## `position` would also pin the sideways place, which is still the old one meanwhile.
func _fit() -> void:
	%Rows.fit(size.x)
	%LayersPanel.room = size.y - %Bar.size.y - 24.0
	%LayersPanel.offset_left = %LayersPanel.offset_right - minf(LAYERS_WIDTH, size.x - 16.0)
	%LayersPanel.offset_top = %Bar.size.y + 8.0
	%LayersPanel.offset_bottom = %LayersPanel.offset_top
	%PicturePanel.above = %Bar.size.y
	if size.x < WIDE and %PicturePanel.visible:
		%ShowLayers.button_pressed = false


func _process(_delta: float) -> void:
	_objects.top_edge = %Bar.size.y
	_objects.refresh()
	if %Dropper.button_pressed:
		%Chosen.visible = false # It would be in the picture the colour comes from.
	if %ExtendFrame.visible:
		%Chosen.visible = false # It has handles of its own.
	%Masks.visible = not %Dropper.button_pressed
	if _typing.visible:
		if _typing.item is BoardShape:
			# It grows while one types, with its arrows.
			var shape := _typing.item as BoardShape
			shape.box = _box_before_typing
			shape.box = shape.box_for(_typing.text, _typing.letters, _typing.look)
			_typing.at = shape.label_place()
		_typing.follow(_board.active.get_global_transform_with_canvas())
	%Waiting.visible = _maker.is_busy()
	if _maker.is_busy():
		%Waiting.show_at(_board.get_global_transform_with_canvas(), "%s, %d s" % [_maker.stage(), _maker.seconds()])
	if not _arrived.is_empty() and _is_idle():
		_put_arrived(_arrived.pop_front())


## Is one working in this panel? Keys are not for the board while one writes in a chat,
## a note or a field of a panel here.
func _has_keys() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	return is_visible_in_tree() and focused != null and (focused == _typing or is_ancestor_of(focused) and not _is_field(focused))


func _is_field(control: Control) -> bool:
	return control != _typing and (control is LineEdit or control is TextEdit)


## Keys and presses, before Minerva sees them. What is used here must not also reach
## Minerva: its Ctrl+Z, for one, opens the tab again that was closed last.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or %PoseEditor.visible:
		return # The pose editor has its own Undo.
	var button := event as InputEventMouseButton
	if button != null and button.pressed:
		_on_press(button)
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and _has_keys() and _use_key(key):
		get_viewport().set_input_as_handled()


## A press anywhere else ends the typing, before anything else sees the press.
func _on_press(button: InputEventMouseButton) -> void:
	var is_here := get_global_rect().has_point(button.position)
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused) and _is_field(focused) and not focused.get_global_rect().has_point(button.position):
		focused.release_focus()
	if button.button_index != MOUSE_BUTTON_LEFT:
		return
	%Message.text = ""
	# The text and colour controls change what is being typed.
	_ended_typing = _typing.visible and not [_typing, %TextBar, %TextStyles, %Color, %InkColor].any(
		func(part: Control) -> bool: return part.get_global_rect().has_point(button.position))
	if _ended_typing:
		_typing.finish()
	if is_here and not %Bar.get_global_rect().has_point(button.position):
		%Rows.close()
		if not _typing.visible and not [%LayersPanel, %PicturePanel].any(func(list: Control) -> bool:
				return list.visible and list.get_global_rect().has_point(button.position)):
			_view.grab_focus()


## Minerva's Save wants the picture at once, and new text is drawn with the next frame only.
func _finish_and_repeat(key: InputEventKey) -> void:
	_typing.finish()
	await RenderingServer.frame_post_draw
	get_viewport().push_input(key)


## True when the key does something here.
func _use_key(key: InputEventKey) -> bool:
	if key.keycode == KEY_TAB:
		if _typing.visible and _typing.item is BoardShape:
			_typing.finish()
		if _typing.visible or _objects.only() is not BoardShape or _objects.only() is BoardBubble:
			return false
		_add_branch()
		return true
	if not key.is_command_or_control_pressed():
		return false
	if key.keycode == KEY_S and _typing.visible:
		_finish_and_repeat(key.duplicate())
		return true
	var property: String = {KEY_B: "bold", KEY_I: "italic", KEY_U: "underline"}.get(key.keycode, "")
	if property != "" and not key.shift_pressed and (_typing.visible or _objects.chosen.any(_has_text)):
		_set_look(property, not _shown_look().get(property))
		return true
	if _typing.visible:
		return false
	match key.keycode:
		KEY_Z when key.shift_pressed:
			_on_panel_redo_request()
		KEY_Y:
			_on_panel_redo_request()
		KEY_Z:
			_on_panel_undo_request()
		KEY_V:
			_paste()
		KEY_C:
			_copy()
		KEY_A:
			_select_all()
		KEY_D:
			_choose_nothing()
		KEY_I when key.shift_pressed:
			_invert_selection()
		_:
			return false
	return true


## Delete takes the chosen objects away; Esc chooses nothing.
func _unhandled_key_input(event: InputEvent) -> void:
	if %PoseEditor.visible or not _has_keys():
		return
	if %ExtendFrame.visible:
		if event.is_action_pressed("ui_cancel"):
			%ExtendFrame.close()
		return
	if event.is_action_pressed("ui_text_delete") or event.is_action_pressed("ui_text_backspace"):
		_remove()
	elif event.is_action_pressed("ui_cancel") and _picking >= 0:
		_open_picture_panel()
	elif event.is_action_pressed("ui_cancel") and not _objects.is_busy():
		_choose_nothing()
	elif event.is_action_pressed("ui_text_newline") and _objects.only() is BoardShape and not _typing.visible:
		# Enter on a subtopic adds the next one beside it; on another shape it edits the text.
		var above := TopicTree.new(_board).parent_of(_objects.only())
		if above is BoardShape:
			_objects.choose_one(above)
			_add_branch()
		else:
			_edit(_objects.only())
		get_viewport().set_input_as_handled()
	elif (_objects.only() is BoardShape and not _typing.visible and event is InputEventKey and event.pressed
			and (event as InputEventKey).unicode > 32 and not event.is_command_or_control_pressed()):
		# Typing with a shape chosen goes into the shape.
		_edit(_objects.only())
		_typing.insert_text_at_caret(char((event as InputEventKey).unicode))
		get_viewport().set_input_as_handled()


func _on_board_gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var button := mouse as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		_is_pressed = button.pressed
	elif button == null and _is_pressed and not mouse.button_mask & MOUSE_BUTTON_MASK_LEFT and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		# When the press brought Minerva to the front, the release may never come.
		var release := InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.position = _last_at
		_on_board_gui_input(release)
	_last_at = mouse.position
	if _ended_typing:
		# This press only ended the typing, as in Excalidraw.
		_ended_typing = button == null or button.pressed
		return
	if button != null and button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom(mouse.position, 1.1)
	elif button != null and button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom(mouse.position, 1.0 / 1.1)
	elif button != null and (button.button_index == MOUSE_BUTTON_MIDDLE
			or button.button_index == MOUSE_BUTTON_LEFT and (_is_left_panning() if button.pressed else _pan_button == MOUSE_BUTTON_LEFT)):
		if button.pressed and _pan_button == MOUSE_BUTTON_NONE and _stroke == null and not _erasing:
			_start_pan(button.button_index, mouse.position)
		elif not button.pressed and button.button_index == _pan_button:
			_end_pan()
	elif _pan_button != MOUSE_BUTTON_NONE:
		_camera.pan(mouse.position - _pan_from)
		_pan_from = mouse.position
		if button != null and not button.pressed and button.button_index == _pan_button:
			_end_pan()
	elif _picking >= 0:
		if button != null and not button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			_pick_at(mouse.position)
	elif %ExtendFrame.visible:
		_reader.read(mouse, Transform2D.IDENTITY, Time.get_ticks_usec())
		%ExtendFrame.use(mouse, button)
	elif %Dropper.button_pressed and _stroke == null and not _erasing:
		_sample_with(mouse, button)
	elif %Area.is_busy() or _tool in _area_ways and not _is_drawing() and not _reader.is_eraser():
		_reader.read(mouse, Transform2D.IDENTITY, Time.get_ticks_usec())
		%Area.use(_area_ways.get(_tool, 0), mouse, button)
	elif %Masks.is_busy() or _tool in _mask_ways and not _is_drawing():
		_reader.read(mouse, Transform2D.IDENTITY, Time.get_ticks_usec())
		%Masks.use(_mask_ways.get(_tool, 0), mouse, button, _reader.is_eraser())
	elif _tool == %Smudge and not _is_drawing() and not _reader.is_eraser():
		_smudge_with(mouse, button)
	elif %Points.button_pressed and _objects.only() is BoardShape:
		_change_spots_with(mouse, button)
	elif _objects.is_busy() or (%Select.button_pressed and _stroke == null and not _erasing
			and not _reader.is_eraser()):
		_reader.read(mouse, Transform2D.IDENTITY, Time.get_ticks_usec())
		_objects.use(mouse, button)
	elif _figures.is_busy() or (_tool in _forms and _stroke == null and not _erasing and not _reader.is_eraser()):
		_reader.read(mouse, Transform2D.IDENTITY, Time.get_ticks_usec())
		if button != null and button.pressed and not _board.active.can_change():
			_say_unchangeable()
		else:
			_figures.use(_forms[_tool], mouse, button)
	elif %Text.button_pressed and button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_type_at(mouse.position)
	elif %Move.button_pressed and (_moving != null or _stroke == null and not _erasing):
		_move_layer_with(mouse, button)
	elif _framing != null or _tool == %Frame and not _is_drawing() and not _reader.is_eraser():
		_reader.read(mouse, Transform2D.IDENTITY, Time.get_ticks_usec())
		_frame_with(mouse, button)
	elif _tool == %Bucket and not _is_drawing() and not _reader.is_eraser():
		_reader.read(mouse, Transform2D.IDENTITY, Time.get_ticks_usec())
		if button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT and _is_idle():
			_pour_at(mouse.position)
	elif _inside.is_drawing() or %Area.area != null and not _is_drawing():
		_draw_inside_with(mouse, button)
	else:
		_draw_with(mouse, button)


func _is_drawing() -> bool:
	return _stroke != null or _erasing or _inside.is_drawing()


## The pen and the eraser while an area is chosen.
func _draw_inside_with(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var sample := _reader.read(mouse, _board.active.get_global_transform_with_canvas().affine_inverse(), Time.get_ticks_usec())
	var on_screen := lerpf(ERASER_SMALL, ERASER_LARGE, sample.pressure)
	if button == null:
		_inside.move(sample, on_screen / _camera.zoom.x)
		if _inside.is_drawing() and _is_erasing_with(sample):
			_ring.show_at(mouse.position, on_screen)
	elif button.button_index != MOUSE_BUTTON_LEFT:
		return
	elif not button.pressed:
		_inside.stop()
		_ring.visible = false
	elif not _board.active.can_change():
		_say_unchangeable()
	elif _is_erasing_with(sample):
		_inside.start_erasing(sample, on_screen / _camera.zoom.x)
	else:
		_inside.start_stroke(sample, _color, _thickness)


func _is_erasing_with(sample: PenSample) -> bool:
	return sample.eraser or %Eraser.button_pressed


func _say_outside() -> void:
	%Message.text = "That is outside of the chosen area, so nothing was changed. Deselect (Ctrl+D) to work anywhere."


## The bucket colours a shape or a line that is tapped, which stays what it is, or fills
## the place between lines.
func _pour_at(on_screen: Vector2) -> void:
	if not _board.active.can_change():
		_say_unchangeable()
		return
	var place := _board.get_global_transform_with_canvas().affine_inverse() * on_screen
	var item := _board.item_at(place, 0.0)
	var changes := {}
	if item is BoardShape and (item as BoardShape).form != BoardShape.Form.UNDERLINE:
		changes = {"filled": true, "fill": _color}
	elif item is PenStroke or item is BoardText or item is BoardArrow:
		changes = {"color": _color}
	if changes.is_empty() or %Area.area != null:
		%Area.pour(on_screen, _color)
		return
	_board.begin_action()
	_board.swap([item] as Array[BoardItem], [item.with(changes)] as Array[BoardItem])
	_board.end_action()


func _smudge_with(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var sample := _reader.read(mouse, _board.active.get_global_transform_with_canvas().affine_inverse(), Time.get_ticks_usec())
	var radius := _smudge.radius_for(sample.pressure) * sample.unit
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if not button.pressed:
			_smudge.stop()
			_ring.visible = false
		elif _board.active.can_change():
			_smudge.start(sample.position, radius, %Area.area)
		else:
			_say_unchangeable()
	elif button == null and _smudge.is_busy():
		_smudge.move(sample.position, radius)
		_ring.show_at(mouse.position, radius / sample.unit)


func _on_smudged(objects: int) -> void:
	if objects > 0:
		%Message.text = "Smudging turned %d object%s into a picture. Undo brings %s back." % [
			objects, "s" if objects > 1 else "", "them" if objects > 1 else "it"]


## What was cut out is chosen, so that it can be moved at once.
func _on_cut_out(items: Array[BoardItem]) -> void:
	%Select.button_pressed = true
	_objects.choose(items)


func _can_change_area() -> bool:
	if %Area.area != null and not _board.active.can_change():
		_say_unchangeable()
		return false
	return true


func _remove() -> void:
	if _tool in _area_ways:
		if _can_change_area():
			%Area.take_out(false)
	elif _tool in _mask_ways:
		%Masks.clear()
	else:
		_objects.remove_chosen()


func _choose_nothing() -> void:
	if _tool in _area_ways or _tool == %Smudge:
		%Area.set_area(null)
	else:
		_objects.choose_one(null)


## Moves the layer whose ink is under the pen. It is outlined while the pen hovers,
## so one sees what will move before touching. Nothing outlined, nothing moves.
func _move_layer_with(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var to_screen := _board.get_global_transform_with_canvas()
	var here := to_screen.affine_inverse() * mouse.position
	if _moving == null:
		var layer := _board.layer_at(here, PICK_REACH / _camera.zoom.x)
		_outline.visible = false
		if layer != null and button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT:
			_board.begin_action()
			_board.choose(layer)
			_moving = layer
			_move_from = here - layer.position
		if layer != null:
			_outline.show_for(layer, to_screen * layer.area())
		return
	_moving.position = here - _move_from
	_outline.show_for(_moving, to_screen * _moving.area())
	if button != null and button.button_index == MOUSE_BUTTON_LEFT and not button.pressed:
		_board.end_action()
		_moving = null


func _type_at(on_screen: Vector2) -> void:
	if not _board.active.can_change():
		_say_unchangeable()
		return
	var to_screen := _board.active.get_global_transform_with_canvas()
	var here := to_screen.affine_inverse() * on_screen
	var there := _board.item_at(here + _board.active.position, 0.0)
	if there is BoardText or there is BoardFigure:
		_edit(there)
		return
	var letters := _letters_on_screen / _camera.zoom.x
	var half_line := _look.size_of("").y * letters * 0.5
	_typing.start(null, here - Vector2(0.0, half_line), letters, _color, _look)
	_show_look()
	_typing.follow(to_screen)


## A text, or the text in a shape or on an arrow.
func _edit(item: BoardItem) -> void:
	if item is BoardPose:
		_edit_pose(item)
		return
	if item is BoardShot:
		_objects.choose_one(item)
		_use_for_picture()
		return
	_board.choose(item.get_parent())
	var figure := item as BoardFigure
	if figure == null:
		var text := item as BoardText
		text.visible = false
		_typing.start(text, text.turn() * text.at, text.letters, text.color, text.look)
	else:
		figure.show_label(false)
		if figure is BoardShape:
			_box_before_typing = (figure as BoardShape).box
		var is_new := figure.text == ""
		_typing.start(figure, figure.label_place(), _letters_on_screen / _camera.zoom.x if is_new else figure.letters,
			figure.ink_shown(), _look if is_new else figure.look)
	_show_options()
	_typing.follow(_board.active.get_global_transform_with_canvas())


## The finished text is chosen, so that it can be moved at once, as in Excalidraw.
func _on_typing_finished(typed: String) -> void:
	_view.grab_focus() # Or the next key would go nowhere.
	var before := _typing.item
	var after: BoardItem = null
	var is_empty := typed.strip_edges().is_empty()
	var now := {"text": "" if is_empty else typed, "letters": _typing.letters,
		"color": _typing.ink, "look": _typing.look}
	if before is BoardFigure:
		var figure := before as BoardFigure
		figure.show_label(true)
		now.erase("color")
		now["ink"] = figure.ink if _typing.ink == figure.ink_shown() else _typing.ink
		if before is BoardShape:
			(before as BoardShape).box = _box_before_typing
		after = before.with(now)
		if after is BoardShape:
			(after as BoardShape).fit_text()
	else:
		if before != null:
			before.visible = true
		if not is_empty:
			after = (before.with(now) if before != null
				else BoardText.make(typed, _typing.at, _typing.letters, _typing.ink, _typing.look))
	if before != null and now.keys().all(func(key: String) -> bool: return before.get(key) == now[key]):
		after.free()
		after = before
	else:
		_board.begin_action()
		if before != null:
			var by: Array[BoardItem] = []
			if after != null:
				by.append(after)
			_board.swap([before] as Array[BoardItem], by)
		elif after != null:
			_board.active.add_child(after)
		_board.end_action()
		_board.follow()
	%Select.button_pressed = true
	_objects.choose_one(after)


## A new shape is chosen, so that one can type into it or move it at once.
func _on_figure_drawn(figure: BoardFigure) -> void:
	%Select.button_pressed = true
	_objects.choose_one(figure)
	if figure is BoardBubble:
		_edit(figure)


func _on_fill_toggled(on: bool) -> void:
	_figures.filled = on
	_change_those(func(item: BoardItem) -> bool: return item is BoardShape, {"filled": on})


func _on_route_selected(route: int) -> void:
	_figures.route = route as ArrowRoute.Kind
	_change_those(func(item: BoardItem) -> bool: return item is BoardArrow, {"route": route})


## Adds a connection point where one taps the edge of the chosen shape, or takes an
## added one away. A tap elsewhere ends it.
func _change_spots_with(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var shape := _objects.only() as BoardShape
	var to_layer := (shape.get_parent() as PenLayer).get_global_transform_with_canvas().affine_inverse()
	var here := to_layer * mouse.position
	var reach := FigureTool.SPOT_REACH * to_layer.get_scale().x
	var spot := shape.spot_at(here, reach)
	var edge := shape.spot_on_edge(here)
	var is_on_edge := shape.spot_place(edge).distance_to(here) < reach
	%Spots.show_for(shape, spot)
	if button == null or not button.pressed or button.button_index != MOUSE_BUTTON_LEFT:
		return
	var added := shape.added.duplicate()
	if spot in added:
		added.erase(spot)
	elif is_on_edge and spot == BoardItem.NOWHERE:
		added.append(edge)
	elif not is_on_edge:
		%Points.button_pressed = false
		return
	_change_those(func(item: BoardItem) -> bool: return item is BoardShape, {"added": added})
	%Spots.show_for(_objects.only(), BoardItem.NOWHERE)


## Adds a subtopic to the chosen topic, and one can type into it at once.
func _add_branch() -> void:
	var topic := _objects.only() as BoardShape
	if topic == null or not _is_idle():
		return
	_board.begin_action()
	var kid := TopicTree.new(_board).add_kid(topic)
	_board.end_action()
	_board.follow()
	_objects.choose_one(kid)
	_edit(kid)


## The chosen topic with its subtopics, or the whole board.
func _outline_text() -> String:
	return TopicTree.new(_board).outline(_objects.only() if _objects.only() is BoardShape else null)


func _copy_outline() -> void:
	var outline := _outline_text()
	if outline == "":
		%Message.text = "There are no topics yet, so there is no outline."
		return
	DisplayServer.clipboard_set(outline)
	%Message.text = "The outline is copied, %d lines." % outline.split("\n").size()


func _save_outline() -> void:
	var outline := _outline_text()
	if outline == "":
		%Message.text = "There are no topics yet, so there is no outline."
		return
	_ask_where("*.txt;Text", "outline.txt", func(path: String) -> void: _write_outline(path, outline))


func _ask_where(kinds: String, file_name: String, then: Callable, mode: FileDialog.FileMode = FileDialog.FILE_MODE_SAVE_FILE) -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = [kinds]
	dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	dialog.current_file = file_name
	add_child(dialog)
	dialog.file_selected.connect(func(path: String) -> void:
		then.call(path)
		dialog.queue_free())
	dialog.files_selected.connect(func(paths: PackedStringArray) -> void:
		then.call(paths)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered_ratio(0.6)


## What is chosen, for this board; and as a picture, for other programs.
func _copy() -> void:
	if not _is_idle():
		return
	_copies.take(_objects.chosen)
	var picture := await _picture_for_file()
	if picture == null:
		%Message.text = "There is nothing to copy."
		return
	var trouble := _copies.give_away(picture)
	%Message.text = trouble if trouble != "" else "Copied, also as a picture of %d x %d for other programs." % [picture.get_width(), picture.get_height()]


func _paste() -> void:
	if not _is_idle() or not _board.active.can_change():
		return
	var image: Image = DisplayServer.clipboard_get_image() if DisplayServer.clipboard_has_image() else null
	if _copies.is_newest(image):
		_board.begin_action()
		var pasted := _copies.put_on(_board.active, 24.0 / _camera.zoom.x)
		_board.end_action()
		%Select.button_pressed = true
		_objects.choose(pasted)
	elif image != null:
		_insert([_as_picture(image)], _view.size * 0.5)


func _on_file_pressed(id: int) -> void:
	if _typing.visible:
		_typing.finish()
	if not _is_idle():
		return
	match id:
		FileDo.INSERT:
			_ask_where(PICTURE_KINDS, "", func(paths: PackedStringArray) -> void: _insert_files(paths, _view.size * 0.5),
				FileDialog.FILE_MODE_OPEN_FILES)
		FileDo.COPY:
			_copy()
		FileDo.EXPORT:
			var picture := await _picture_for_file()
			if picture == null:
				%Message.text = "There is nothing on the board to make a picture of."
			else:
				_ask_where("*.png;Picture", "board.png", func(path: String) -> void: _write_picture(path, picture))


func _insert_files(paths: PackedStringArray, on_screen: Vector2) -> void:
	var pictures: Array[BoardPicture] = []
	var unread: Array[String] = []
	for path: String in paths:
		var image := Image.new()
		if image.load(path) == OK:
			pictures.append(_as_picture(image))
		else:
			unread.append(path.get_file())
	if not pictures.is_empty():
		_insert(pictures, on_screen)
	if not unread.is_empty():
		%Message.text = "Not a picture that can be read: %s." % ", ".join(unread)


## An image from elsewhere, at one pixel for each on the screen or smaller, so that it fits.
func _as_picture(image: Image) -> BoardPicture:
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	var longest := maxi(image.get_width(), image.get_height())
	if longest > BoardArea.LARGEST:
		var smaller := Vector2i((Vector2(image.get_size()) * BoardArea.LARGEST / longest).floor()).max(Vector2i.ONE)
		image.resize(smaller.x, smaller.y, Image.INTERPOLATE_LANCZOS)
	image.premultiply_alpha()
	var size := Vector2(image.get_size())
	var most := _view.size * PICTURE_SHARE
	return BoardPicture.make(image, Rect2(Vector2.ZERO, size * minf(minf(most.x / size.x, most.y / size.y), 1.0) / _camera.zoom.x))


## Side by side around this place of the view, on the layer in use, and chosen.
func _insert(pictures: Array[BoardPicture], on_screen: Vector2) -> void:
	if not _board.active.can_change():
		_say_unchangeable()
		for picture: BoardPicture in pictures:
			picture.free()
		return
	var gap := GAP / _camera.zoom.x
	var wide := -gap
	for picture: BoardPicture in pictures:
		wide += picture.box.size.x + gap
	var at := _board.active.get_global_transform_with_canvas().affine_inverse() * on_screen - Vector2(wide * 0.5, 0.0)
	_board.begin_action()
	for picture: BoardPicture in pictures:
		picture.box.position = at - Vector2(0.0, picture.box.size.y * 0.5)
		at.x += picture.box.size.x + gap
		_board.active.add_child(picture)
	_board.end_action()
	%Select.button_pressed = true
	var items: Array[BoardItem] = []
	items.assign(pictures)
	_objects.choose(items)


## What is chosen, or everything one can see on the board; see-through where nothing is.
func _picture_for_file() -> Image:
	var is_whole := _objects.chosen.is_empty() or _objects.only() is BoardShot
	var items: Array[BoardItem] = []
	for layer: PenLayer in _board.get_children():
		for item: BoardItem in layer.get_children():
			if item.is_ink() and layer.visible and (is_whole or item in _objects.chosen):
				items.append(item)
	var part := _area_of(items)
	if _objects.only() is BoardShot:
		part = (_objects.only() as BoardShot).frame()
		items.assign(items.filter(func(item: BoardItem) -> bool: return part.intersects(_area_of([item] as Array[BoardItem]))))
	if not part.has_area():
		return null
	var size := Vector2i((part.size / _pixel_for(items, part)).round()).max(Vector2i.ONE)
	var picture := (await _pictures.shoot_all(part, size) if is_whole
		else await _pictures.shoot_on(items, part, size, Color.TRANSPARENT))
	return await _pictures.for_file(picture)


## How large a pixel may be on the board, so that the sharpest of the pictures keeps its
## detail; drawings alone get 2048 pixels.
func _pixel_for(items: Array[BoardItem], part: Rect2) -> float:
	var are_pictures := not items.is_empty() and items.all(func(item: BoardItem) -> bool: return item is BoardPicture)
	var pixel := INF if are_pictures else maxf(part.size.x, part.size.y) / 2048.0
	for item: BoardItem in items:
		if item is BoardPicture:
			pixel = minf(pixel, (item as BoardPicture).unit())
	return maxf(pixel, maxf(part.size.x, part.size.y) / BoardArea.LARGEST)


## Makes one picture of all that one sees.
func _flatten() -> void:
	var panel: PicturePanel = %PicturePanel
	if panel.is_busy or _maker.is_busy():
		%Message.text = "A picture is still being made. Flatten after that."
		return
	if panel.is_shooting or _is_flattening or not _is_idle():
		%Message.text = "One moment, then try again."
		return
	var items: Array[BoardItem] = []
	var most := FLAT_PIXELS
	for layer: PenLayer in _board.get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			if item.is_ink():
				items.append(item)
				if item is BoardPicture:
					most = maxi(most, (item as BoardPicture).image.get_width() * (item as BoardPicture).image.get_height())
	var part := _area_of(items)
	if not part.has_area():
		%Message.text = "There is nothing to flatten."
		return
	var alone := items[0] as BoardPicture if items.size() == 1 else null
	# Where its edge was rubbed out, flattening makes it smaller.
	if alone != null and alone.image.get_used_rect().size == alone.image.get_size():
		%Message.text = "This is one picture already."
		return
	var pixel := maxf(_pixel_for(items, part), sqrt(part.get_area() / most))
	_is_flattening = true
	var image := await _pictures.shoot_all(part, Vector2i((part.size / pixel).round()).max(Vector2i.ONE))
	_is_flattening = false
	var picture := BoardPicture.make_trimmed(image, part)
	if picture == null:
		%Message.text = "There is nothing to flatten."
		return
	# Image 1 would else still be the old picture, which is hidden now.
	var was_image: bool = panel.is_single() and panel.slots[0].kind == PictureSlot.Kind.THINGS
	_board.put_flattened(picture)
	if was_image:
		panel.put(0, PictureSlot.of_items([picture] as Array[BoardItem]))
	if _tool == %Select:
		_objects.choose([picture] as Array[BoardItem])
	%Message.text = "All that you see is one picture now. The layers it came from are hidden: show them to change them, or Undo."


func _write_picture(path: String, picture: Image) -> void:
	if not path.ends_with(".png"):
		path += ".png"
	if picture.save_png(path) != OK:
		%Message.text = "The picture could not be saved to %s." % path
		push_error(%Message.text)
		return
	%Message.text = "The picture is saved to %s." % path


## What these objects cover on the board.
func _area_of(items: Array[BoardItem]) -> Rect2:
	var all := Rect2()
	for item: BoardItem in items:
		var box := item.covers()
		box.position += (item.get_parent() as PenLayer).position
		all = box if item == items[0] else all.merge(box)
	return all


func _on_ai_pressed() -> void:
	if %PicturePanel.visible:
		%PicturePanel.visible = false
	else:
		_open_picture_panel()


func _open_picture_panel() -> void:
	%ExtendFrame.close()
	_picking = -1
	if not _maker.is_busy():
		%PicturePanel.left = _maker.left()
	%PicturePanel.visible = true


## What is chosen on the board goes into the images.
func _use_for_picture() -> void:
	var frame := _objects.only() as BoardShot
	if frame != null:
		%PicturePanel.put_shot(frame)
	else:
		%PicturePanel.put_items(_objects.chosen)
	_open_picture_panel()


## The picture with the new mask is what one wants changed.
func _on_mask_changed(picture: BoardPicture) -> void:
	%PicturePanel.put_masked(picture)
	if picture.mask != null and not %PicturePanel.visible:
		%Message.text = "AI may change the red part. Tap the AI button and say what should be there. The pen's eraser end, or Alt, takes away."


func _use_area_as_mask() -> void:
	if not _is_idle():
		return
	var why_not: String = %Masks.take_area(%Area.area)
	if why_not != "":
		%Message.text = why_not
		return
	%Area.set_area(null)
	%MaskBrush.button_pressed = true


## The chosen change is what one wants to do over, or further.
func _use_mask_again() -> void:
	if not _is_idle():
		return
	%Masks.use_again(_objects.only() as BoardPicture)
	%MaskBrush.button_pressed = true


## From the AI panel, which makes room.
func _draw_mask() -> void:
	%PicturePanel.visible = false
	%MaskBrush.button_pressed = true
	%Message.text = "Paint over what AI may change, then tap the AI button."


## The panel makes room, because in a narrow pane it covers most of the board.
func _start_picking(index: int) -> void:
	%PicturePanel.visible = false
	_picking = index
	%Message.text = "Tap what is to be image%d. Esc goes back." % (index + 1)


func _pick_at(on_screen: Vector2) -> void:
	var to_board := _board.get_global_transform_with_canvas().affine_inverse()
	var item := _board.item_at(to_board * on_screen, ObjectTool.REACH / _camera.zoom.x)
	if item == null:
		%Message.text = "Nothing is there. Tap what is to be image%d. Esc goes back." % (_picking + 1)
		return
	if item is BoardShot:
		%PicturePanel.put_shot(item)
	else:
		var those: Array[BoardItem] = [item]
		if item in _objects.chosen:
			those = _objects.chosen.duplicate()
		elif item is not BoardPicture and item is not BoardPose:
			# A drawing is all that is drawn on its layer, as a layer was in v2.
			those.assign(item.get_parent().get_children().filter(func(other: BoardItem) -> bool:
				return other is not BoardPicture and other is not BoardPose and other is not BoardShot))
		%PicturePanel.put(_picking, PictureSlot.of_items(those))
	_open_picture_panel()


func _load_image(path: String, index: int) -> void:
	var image := Image.new()
	if image.load(path) != OK:
		%Message.text = "Not a picture that can be read: %s." % path.get_file()
		return
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	%PicturePanel.put(index, PictureSlot.of_file(image))


## Opens the pose editor for this image; the person comes on the board as well.
func _pose_image(index: int) -> void:
	var slot: PictureSlot = %PicturePanel.slots[index]
	var there: Array[BoardItem] = []
	if slot != null:
		there = slot.items(_board)
	_edit_pose(there[0] as BoardPose if there.size() == 1 and there[0] is BoardPose else null)
	if %PoseEditor.visible:
		_posing_image = index


## Generate uses the words alone; Edit sends the images too.
func _make_picture(is_edit: bool) -> void:
	var panel: PicturePanel = %PicturePanel
	if panel.is_busy or _maker.is_busy() or panel.is_shooting or not _is_idle():
		%Message.text = "One moment, then try again."
		return
	panel.is_busy = true
	panel.visible = false # As in v2: one sees where the picture comes.
	var words: String = %PictureWords.text.strip_edges()
	var shot := panel.shot() if is_edit else null
	var is_over := is_edit and panel.is_single() and panel.slots[0].kind == PictureSlot.Kind.THINGS
	var masked := panel.masked_picture() if is_edit and panel.uses_mask() else null
	var starts_from_picture := is_edit and panel.is_single() and masked == null
	var pixels := panel.pixels()
	var sent: Array[Image] = []
	var mask: Image = null
	_making_about = words if not is_edit else ""
	_making_role = -1
	_making_mask = null
	_extending = {}
	if masked != null:
		# Tried on 2026-12-28: a newer model without a mask repaints the rest as it likes.
		var crop := panel.around_mask(masked)
		pixels = Vector2i.ONE * BoardCamera.POSE_PIXELS
		_making_role = PicturePrompt.Role.BACKGROUND
		%Waiting.box = crop
		_changing = {"id": masked.id, "from": _area_of([masked] as Array[BoardItem]), "mask": masked.mask}
		sent = [await _pictures.shoot_around(crop, _with_changes(masked))]
		var all := BoardArea.empty(Vector2i.ONE * 8)
		all.fill(Color.WHITE)
		_making_within = await _pictures.shoot_over(masked, all, crop, pixels)
		_making_mask = await _pictures.shoot_over(masked, masked.mask, crop, pixels)
		mask = await _pictures.widened(_making_mask)
	elif is_edit:
		words = (words + "\n" + panel.added_words()).strip_edges()
		var sources: Array[BoardItem] = []
		for slot: PictureSlot in panel.filled():
			sources.append_array(slot.items(_board))
		if shot != null:
			pixels = PicturePanel.SIZES[shot.shape()]
			_making_role = PicturePrompt.Role.BACKGROUND
			sources = [shot]
		if starts_from_picture:
			var source := sources[0] as BoardPicture if sources.size() == 1 else null
			_making_about = source.about if source != null else ""
			_making_role = source.role if source != null else -1
			pixels = PicturePanel.pixels_for(panel.slots[0].box(_board).size if is_over else Vector2(panel.slots[0].image.get_size()))
		if is_over:
			%Waiting.box = panel.slots[0].box(_board)
		else:
			_wait_beside(sources, pixels)
		if panel.is_posing():
			_making_about = (sources[0] as BoardPicture).about
			sent = await _pictures.shoot_posing([sources[0]] as Array[BoardItem], sources[1], pixels)
		else:
			sent.assign((await panel.shoot(starts_from_picture)).filter(func(one: Image) -> bool: return one != null))
	else:
		_wait_beside([] as Array[BoardItem], pixels)
	_maker.settings = panel.settings.values(panel.workflow(), starts_from_picture)
	_maker.start(words, sent, pixels, mask)
	panel.use_mask_again()


## This picture and what was changed in it before.
func _with_changes(picture: BoardPicture) -> Array[BoardItem]:
	var those: Array[BoardItem] = [picture]
	for layer: PenLayer in _board.get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			if item is BoardPicture and (item as BoardPicture).part_of == picture.id:
				those.append(item)
	return those


## Shows the chosen picture with sides one can drag outwards, and room to do that.
func _open_extending() -> void:
	if not _is_idle():
		return
	if _objects.chosen.any(func(item: BoardItem) -> bool: return item.angle != 0.0):
		%Message.text = "Turn the picture upright first, then it can be extended."
		return
	%PicturePanel.visible = false
	%ExtendFrame.open(_board, _objects.chosen, _area_of(_objects.chosen))
	var box: Rect2 = %ExtendFrame.box
	var room := box.grow(maxf(box.size.x, box.size.y) * 0.35)
	var view := _board.get_global_transform_with_canvas().affine_inverse() * Rect2(Vector2(0.0, %Bar.size.y), _view.size - Vector2(0.0, %Bar.size.y))
	if not view.encloses(room):
		_camera.show_area(room)
		_show_zoom()


## Asks for the new part around the picture. What is sent is what one sees in its place
## up to the picture's own layer: a part added before belongs to it, a character in front
## of it does not.
func _extend() -> void:
	var panel: PicturePanel = %PicturePanel
	var wanted: ExtendFrame = %ExtendFrame
	if panel.is_busy or _maker.is_busy() or panel.is_shooting or not _is_idle():
		%Message.text = "One picture is still being made. Extend this one after that."
		return
	if not wanted.is_larger():
		%Message.text = "Drag a side or a corner of the frame outwards first."
		return
	panel.is_busy = true
	var words: String = %ExtendWords.text.strip_edges()
	var plan := wanted.plan()
	var source := wanted.sources.filter(func(item: BoardItem) -> bool: return item is BoardPicture)[0] as BoardPicture
	plan["sources"] = wanted.sources.map(func(item: BoardItem) -> int: return item.id)
	plan["from"] = _area_of([wanted.sources[0]] as Array[BoardItem])
	var part := wanted.box
	var shown := _shown_up_to(wanted.sources)
	wanted.close()
	var picture := await _pictures.shoot_on(shown, part, plan.size, Color.TRANSPARENT)
	# The outermost pixels may be a little see-through where the picture ends between two.
	if picture.get_region(Rect2i(Vector2i.ZERO, picture.get_size()).grow(-2)).detect_alpha() != Image.ALPHA_NONE:
		panel.is_busy = false
		%Message.text = "This has see-through places, so there is no whole scene to extend. Choose the picture behind it, or put something below."
		return
	picture.convert(Image.FORMAT_RGB8)
	_making_about = source.about
	_making_role = PicturePrompt.Role.BACKGROUND
	_making_mask = null
	_extending = plan
	%Waiting.box = plan.box
	_maker.settings = {"extend": {"left": plan.add[0], "top": plan.add[1], "right": plan.add[2], "bottom": plan.add[3]}}
	_maker.start(words, [picture] as Array[Image], plan.whole)


func _shown_up_to(items: Array[BoardItem]) -> Array[BoardItem]:
	var shown: Array[BoardItem] = []
	var here: Array[BoardItem] = []
	for layer: PenLayer in _board.get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			if item.is_ink() and item is not BoardPose and item is not BoardBubble:
				here.append(item)
			if item in items:
				shown.append_array(here)
				here.clear()
	return shown


func _wait_beside(items: Array[BoardItem], pixels: Vector2i) -> void:
	%Waiting.box = _free_place(items, pixels)
	if not (_board.get_global_transform_with_canvas().affine_inverse() * Rect2(Vector2.ZERO, _view.size)).encloses(%Waiting.box):
		_camera.show_area(%Waiting.box.merge(_area_of(items)) if not items.is_empty() else %Waiting.box)


## A frame from where one presses to where one lets go; a tap makes none.
func _frame_with(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var here := _board.active.get_global_transform_with_canvas().affine_inverse() * mouse.position
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	if _framing == null:
		if not is_left or not button.pressed:
			return
		if not _board.active.can_change():
			_say_unchangeable()
			return
		_board.begin_action()
		_framing = BoardShot.new()
		_board.active.add_child(_framing)
		_move_from = here
	_framing.box = Rect2(_move_from, here - _move_from).abs()
	if not is_left or button.pressed:
		return
	var made := _framing
	_framing = null
	if minf(made.box.size.x, made.box.size.y) * _camera.zoom.x < PICK_REACH:
		made.free()
		_board.end_action()
		return
	_board.end_action()
	%Select.button_pressed = true
	_objects.choose_one(made)
	%Message.text = "Save or copy what is in the frame with the buttons at the top right. Drag its edge to move it."


## Another shape around the same middle, about as large.
func _shape_shot(shot: BoardShot, shape: int) -> void:
	if not _is_idle():
		return
	var size := Vector2(PicturePanel.SIZES[shape])
	size *= sqrt(shot.box.get_area() / (size.x * size.y))
	var other := shot.with({"box": Rect2(shot.box.get_center() - size * 0.5, size)})
	_board.begin_action()
	_board.swap([shot] as Array[BoardItem], [other] as Array[BoardItem])
	_board.end_action()
	_objects.choose_one(other)


## A free place to the right of what is chosen, as high as that; or the middle of the view.
func _free_place(chosen: Array[BoardItem], pixels: Vector2i) -> Rect2:
	var shape := Vector2(pixels)
	if chosen.is_empty():
		var most := _view.size * 0.6 / _camera.zoom.x
		var size := shape * minf(most.x / shape.x, most.y / shape.y)
		return Rect2(_camera.position - size * 0.5, size)
	var beside := _area_of(chosen)
	var box := Rect2(Vector2(beside.end.x + GAP / _camera.zoom.x, beside.position.y), shape * beside.size.y / shape.y)
	var is_free := false
	while not is_free:
		is_free = true
		for layer: PenLayer in _board.get_children():
			for item: BoardItem in layer.get_children() if layer.visible else []:
				var covered := Rect2(item.covers().position + layer.position, item.covers().size)
				if covered.intersects(box):
					box.position.x = covered.end.x + GAP / _camera.zoom.x
					is_free = false
	return box


func _on_picture_made(image: Image, folder: String) -> void:
	image.convert(Image.FORMAT_RGBA8)
	image.premultiply_alpha()
	if _making_mask != null:
		_making_mask.resize(image.get_width(), image.get_height(), Image.INTERPOLATE_NEAREST)
		_making_within.resize(image.get_width(), image.get_height(), Image.INTERPOLATE_NEAREST)
		var soft := await _pictures.masked(image, _making_mask)
		image = BoardArea.empty(soft.get_size()) # The soft edge must not go beyond the picture.
		image.blit_rect_mask(soft, _making_within, Rect2i(Vector2i.ZERO, soft.get_size()), Vector2i.ZERO)
	if not _extending.is_empty():
		if image.get_size() != _extending.whole:
			_on_picture_failed("it came back in another size; it is kept in %s" % folder)
			return
		# Black, because pictures have their colours multiplied by their alpha; Godot's TRANSPARENT is white.
		image.fill_rect(_extending.hole, Color(0.0, 0.0, 0.0, 0.0))
	var picture := BoardPicture.make_trimmed(image, %Waiting.box)
	if picture == null:
		_on_picture_failed("the picture that came back is empty")
		return
	picture.about = _making_about
	picture.role = _making_role
	_arrived.append(picture)
	%PicturePanel.left = _maker.left()
	%PicturePanel.is_busy = false


## What was chosen stays chosen, so that one can ask for another one at once.
func _put_arrived(picture: BoardPicture) -> void:
	if not _extending.is_empty():
		_put_extension(picture)
		return
	if _making_mask != null:
		_put_change(picture)
		return
	_board.add_on_new_layer(picture, "Made picture")
	%Message.text = "The picture is on a layer of its own."


## Just above the picture it belongs to and its earlier changes, so that what stands in
## front of that stays in front. The mask goes with it, and the next one starts clean.
func _put_change(picture: BoardPicture) -> void:
	var above: PenLayer = null
	var source := _board.find(_changing.id) as BoardPicture
	if source != null:
		picture.part_of = source.id
		picture.made_with = _changing.mask
		for item: BoardItem in _with_changes(source):
			if above == null or item.get_parent().get_index() > above.get_index():
				above = item.get_parent()
		var now := _area_of([source] as Array[BoardItem])
		if now.size.is_equal_approx(_changing.from.size):
			picture.box.position += now.position - _changing.from.position
	# One may have drawn another mask meanwhile; that is for the next change.
	var is_used: bool = source != null and source.mask == _changing.mask
	_board.add_on_new_layer(picture, "Changed part", above, source if is_used else null, source.with({"mask": null}) if is_used else null)
	if _tool in _mask_ways:
		%Select.button_pressed = true # The red would hide what has changed.
	%Message.text = "The change is on a layer of its own. Paint a mask for the next one. For the same part again, choose the change and tap Use this mask."


## Just above the picture it belongs to, also when that has been moved meanwhile.
func _put_extension(picture: BoardPicture) -> void:
	var sources: Array[BoardItem] = []
	for id: int in _extending.sources:
		var item := _board.find(id)
		if item != null:
			sources.append(item)
	var above: PenLayer = null
	for item: BoardItem in sources:
		if above == null or item.get_parent().get_index() > above.get_index():
			above = item.get_parent()
	if not sources.is_empty() and sources[0].id == _extending.sources[0]:
		var now := _area_of([sources[0]] as Array[BoardItem])
		if now.size.is_equal_approx(_extending.from.size):
			picture.box.position += now.position - _extending.from.position
	_extending = {}
	var is_waiting := _tool == %Select and _objects.chosen.all(func(item: BoardItem) -> bool: return item in sources)
	_board.add_on_new_layer(picture, "Extended part", above)
	if is_waiting:
		sources.append(picture)
		_objects.choose(sources)
		%Message.text = "The new part is on a layer of its own; your picture is unchanged. Both are chosen: drag them together, or tap Extend again."
	else:
		%Message.text = "The new part is on a layer of its own; your picture is unchanged."


func _on_picture_failed(why: String) -> void:
	%PicturePanel.left = _maker.left()
	%PicturePanel.is_busy = false
	%Message.text = "The picture could not be made: %s." % why.trim_suffix(".")
	push_error(%Message.text)


func _is_pose(item: BoardItem) -> bool:
	return item is BoardPose


## Opens the pose editor for this person, or for a new one.
func _edit_pose(person: BoardPose) -> void:
	if not _board.active.can_change():
		_say_unchangeable()
		return
	_posed = person
	if person == null:
		%PoseEditor.open(PoseBody.new())
	else:
		%PoseEditor.open(person.body, person.view)


## A new person comes to the middle of the view, a changed one stays where it was.
func _on_pose_finished(changes: Dictionary) -> void:
	var person: BoardPose = null
	_board.begin_action()
	if _posed != null:
		person = _posed.with(changes)
		_board.swap([_posed] as Array[BoardItem], [person] as Array[BoardItem])
	else:
		person = BoardPose.new()
		for property: String in changes:
			person.set(property, changes[property])
		person.metre = _view.size.y * PERSON_SHARE / _board.active.get_global_transform_with_canvas().get_scale().x
		var middle := person.upright_box().get_center()
		person.at = _board.active.get_global_transform_with_canvas().affine_inverse() * (_view.size * 0.5) - middle
		_board.active.add_child(person)
	_board.end_action()
	_posed = null
	%Select.button_pressed = true
	_objects.choose_one(person)
	if _posing_image >= 0:
		%PicturePanel.put(_posing_image, PictureSlot.of_items([person] as Array[BoardItem]))


## Saves the chosen people as one OpenPose picture.
func _save_poses() -> void:
	var people: Array[BoardPose] = []
	people.assign(_objects.chosen.filter(_is_pose))
	var picture := await _pictures.shoot_poses(people)
	_ask_where("*.png;Picture", "pose.png", func(path: String) -> void: _write_pose(path, picture))


func _write_pose(path: String, picture: Image) -> void:
	if picture.save_png(path) != OK:
		%Message.text = "The pose could not be saved to %s." % path
		push_error(%Message.text)
		return
	%Message.text = "The pose is saved to %s. Use it as picture 2 or 3." % path


func _write_outline(path: String, outline: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or not file.store_string(outline + "\n"):
		%Message.text = "The outline could not be saved to %s." % path
		push_error(%Message.text)
		return
	%Message.text = "The outline is saved to %s." % path


func _on_heads_selected(heads: int) -> void:
	_figures.heads = heads as BoardArrow.Heads
	_change_those(func(item: BoardItem) -> bool: return item is BoardArrow, {"heads": heads})


## Sets one property of the text being typed or the chosen texts, and of the next one.
func _set_look(property: String, value: Variant) -> void:
	_look = _shown_look().with(property, value)
	if _typing.visible:
		_typing.look = _typing.look.with(property, value)
		_typing.grab_focus()
	else:
		_change_those(_has_text, func(item: BoardItem) -> Dictionary:
			return {"look": (item.get("look") as TextLook).with(property, value)})
	_show_look()


## Each text grows from its own size, so differences between them stay.
func _step_size(factor: float) -> void:
	if _typing.visible:
		_typing.letters *= factor
		_letters_on_screen = _typing.letters * _camera.zoom.x
		_typing.grab_focus()
	elif not _change_those(_has_text, func(item: BoardItem) -> Dictionary:
			return {"letters": item.get("letters") * factor}):
		_letters_on_screen = clampf(_letters_on_screen * factor, 4.0, 1000.0)
		%Message.text = "The next text gets letters of %d pixels." % roundi(_letters_on_screen)


func _use_usual_size() -> void:
	_letters_on_screen = USUAL_LETTERS
	var letters := USUAL_LETTERS / _camera.zoom.x
	if _typing.visible:
		_typing.letters = letters
		_typing.grab_focus()
	else:
		_change_those(_has_text, {"letters": letters})


func _thicken_chosen() -> void:
	_change_those(func(item: BoardItem) -> bool: return "thickness" in item, {"thickness": %PenSize.value})


func _has_text(item: BoardItem) -> bool:
	return item is BoardText or item is BoardFigure and (item as BoardFigure).text != ""


## Changes the chosen items that `are_meant`, as one Undo step, and leaves the others.
## `changes` are properties, or a function that gives them for each item. False if
## nothing chosen is meant.
func _change_those(are_meant: Callable, changes: Variant) -> bool:
	if not _objects.chosen.any(are_meant):
		return false
	_objects.change_chosen(func(item: BoardItem) -> BoardItem:
		if not are_meant.call(item):
			return item.with({})
		var changed := item.with(changes if changes is Dictionary else changes.call(item))
		if changed is BoardShape:
			(changed as BoardShape).fit_text()
		return changed)
	return true


## The look the bar shows: of the text being typed, else the first chosen one, else the next.
func _shown_look() -> TextLook:
	if _typing.visible:
		return _typing.look
	for item: BoardItem in _objects.chosen:
		if _has_text(item):
			return item.get("look")
	return _look


func _show_look() -> void:
	%TextBar.visible = _tool == %Text or _typing.visible or _tool == %Select and _objects.chosen.any(_has_text)
	%TextStyles.visible = %TextBar.visible
	for button: Control in [%FileGap, %InsertPicture, %SavePicture, %CopyPicture]:
		button.visible = not _typing.visible and not %ExtendFrame.visible
	# Minerva's own Save buttons save the whole board.
	%SavePicture.visible = %CopyPicture.visible and not _objects.chosen.is_empty()
	%TextBar.show_look(_shown_look())
	if _typing.visible and not _typing.centred:
		%Color.color = _typing.ink
	else:
		%Color.color = _objects.chosen[0].color if not _objects.chosen.is_empty() else _color
	%PenSize.ink = %Color.color
	var lines := _objects.chosen.filter(func(item: BoardItem) -> bool: return "thickness" in item)
	%PenSize.visible = _tool in [%Pen, %Smudge, %BrushArea, %MaskBrush] or _tool in _forms or not lines.is_empty()
	%PenSize.set_value_no_signal(_smudge.size if _tool == %Smudge else %Area.brush if _tool == %BrushArea else %Masks.brush if _tool == %MaskBrush else lines[0].get("thickness") if not lines.is_empty()
		else _figures.thickness if _tool in _forms else _thickness)
	_figures.color = _color
	var shapes := _objects.chosen.filter(func(item: BoardItem) -> bool: return item is BoardShape)
	var is_labelling := _typing.visible and _typing.centred
	%Color.visible = (_tool in [%Pen, %Text, %Select, %Bucket] or _tool in _area_ways or _tool in _forms and _tool not in _bubbles) and not is_labelling
	%Dropper.visible = %Color.visible or is_labelling
	%Fill.visible = (_forms.get(_tool, -1) >= 0 and _tool not in _bubbles or not shapes.is_empty()) and not is_labelling
	%Fill.set_pressed_no_signal((shapes[0] as BoardShape).filled if not shapes.is_empty() else _figures.filled)
	%FillColor.visible = %Fill.visible and %Fill.button_pressed
	%FillColor.color = ((shapes[0] as BoardShape).fill_shown() if not shapes.is_empty()
		else _figures.fill if _figures.fill != Color.TRANSPARENT else Color(_color, BoardShape.FILL_STRENGTH))
	var labels := _objects.chosen.filter(func(item: BoardItem) -> bool: return item is BoardFigure and (item as BoardFigure).text != "")
	%InkColor.visible = is_labelling or not labels.is_empty()
	%InkColor.color = _typing.ink if is_labelling else (labels[0] as BoardFigure).ink_shown() if not labels.is_empty() else _color
	%Color.kind = ColorSwatch.Kind.LINE if %FillColor.visible or %InkColor.visible else ColorSwatch.Kind.ALL
	for swatch: ColorSwatch in _paints:
		if _paints[swatch] == _paint and not swatch.visible:
			_paint = "ink" if is_labelling else "color"
	for swatch: ColorSwatch in _paints:
		swatch.is_marked = _paints[swatch] == _paint and %Color.kind == ColorSwatch.Kind.LINE
	%EditPose.visible = _tool == %Select and _objects.only() is BoardPose
	%SavePose.visible = _tool == %Select and _objects.chosen.any(_is_pose)
	%PictureFrom.visible = %MakePicture.visible and _tool == %Select and not _objects.chosen.is_empty()
	if %PicturePanel.visible:
		%PicturePanel.show_state()
	var arrows := _objects.chosen.filter(func(item: BoardItem) -> bool: return item is BoardArrow)
	%Route.visible = _tool == %Arrow or not arrows.is_empty()
	%Route.select((arrows[0] as BoardArrow).route if not arrows.is_empty() else _figures.route)
	var is_one_shape := _tool == %Select and _objects.only() is BoardShape and _objects.only() is not BoardBubble
	%Points.visible = is_one_shape
	%Branch.visible = is_one_shape
	if not is_one_shape:
		%Points.button_pressed = false
	if not %Points.button_pressed and _tool != %Arrow:
		%Spots.visible = false
	%Heads.visible = _tool == %Arrow or not arrows.is_empty()
	%Heads.select((arrows[0] as BoardArrow).heads if not arrows.is_empty() else _figures.heads)
	var extends_now: bool = %ExtendFrame.visible
	%Extend.visible = extends_now or %MakePicture.visible and _tool == %Select and _objects.chosen.any(func(item: BoardItem) -> bool: return item is BoardPicture)
	%ExtendWords.visible = extends_now
	%ExtendCancel.visible = extends_now
	if extends_now:
		for other: Control in [%SelectAll, %Deselect, %Invert, %Remove, %PictureFrom, %Color, %Dropper, %PenSize, %EditPose, %SavePose, %TextBar, %TextStyles]:
			other.visible = false


## Does the thickness slider now speak of a shape or arrow, not of the pen?
func _shows_figure() -> bool:
	for item: BoardItem in _objects.chosen:
		if "thickness" in item:
			return item is BoardFigure
	return _tool in _forms


func _on_tool_pressed(tool: BaseButton) -> void:
	if tool != %Hand: # One may have to look for the picture.
		_picking = -1
	if tool not in [%Hand, %Select]:
		%ExtendFrame.close()
	_outline.visible = false
	%Spots.visible = false
	if tool != %Dropper:
		_tool = tool
		if tool != %Select:
			_objects.choose_one(null)
		if tool in _bubbles:
			%Message.text = "Press on who speaks, drag to where the words go, let go and type." if tool != %Caption else "Tap where the words go, and type."
	_show_options()


## Only what the tool in use needs is in the bar, as in the graphics editor v2.
func _show_options() -> void:
	var selects := _tool == %Select
	var picks_area := _tool in _area_ways
	var has_area: bool = %Area.area != null
	# An area is kept when one takes another tool, but only shown where it does something.
	var works_inside: bool = _tool in [%Smudge, %Pen, %Eraser, %Bucket]
	%Area.visible = picks_area or works_inside
	%AreaMode.visible = picks_area
	%CutOut.visible = picks_area
	%FillArea.visible = picks_area
	%AsMask.visible = picks_area and %MakePicture.visible
	%AsMask.disabled = not has_area
	if _tool != %Hand: # One may have to look for the rest of the picture.
		%Masks.is_in_use = _tool in _mask_ways
	%Masks.shows_brush = _tool == %MaskBrush
	%ClearMask.visible = _tool in _mask_ways
	%ClearMask.disabled = %Masks.to_clear() == null
	%UseMask.visible = selects and %Masks.source_of(_objects.only() as BoardPicture) != null
	%CutOut.disabled = not has_area
	%FillArea.disabled = not has_area
	_figures.is_bubble = _tool in _bubbles
	for button: Button in [%SelectAll, %Deselect, %Invert, %Remove]:
		button.visible = (selects or picks_area) and not _typing.visible
	%Deselect.disabled = not has_area if picks_area else _objects.chosen.is_empty()
	%Remove.disabled = %Deselect.disabled
	if works_inside and has_area:
		%Deselect.visible = true
		%Deselect.disabled = false
	_show_look()


func _select_all() -> void:
	if _tool in _area_ways:
		%Area.choose_view(null)
		return
	%Select.button_pressed = true
	_objects.choose(_board.items_within(_board.area().grow(1.0)))


func _invert_selection() -> void:
	if _tool in _area_ways:
		%Area.choose_view(%Area.area)
		return
	var others: Array[BoardItem] = []
	for item: BoardItem in _board.items_within(_board.area().grow(1.0)):
		if item not in _objects.chosen:
			others.append(item)
	_objects.choose(others)


## The eyedropper colours what is chosen, or the next strokes and texts, and gives
## back the tool that was in use.
func _sample_with(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	if is_left and button.pressed:
		%Sampler.start((%SubViewport as SubViewport).get_texture().get_image(), mouse.position)
	elif %Sampler.is_busy():
		%Sampler.look_at_place(mouse.position)
		if is_left:
			_choose_color(%Sampler.finish(), _paint)
			_tool.button_pressed = true


func _say_unchangeable() -> void:
	%Message.text = "%s is %s, so nothing was changed." % [
		_board.active.title, "locked" if _board.active.locked else "hidden"]


func _zoom(at: Vector2, factor: float) -> void:
	_camera.zoom_at(at, factor)
	_show_zoom()


## In the corner, and only for a moment.
func _show_zoom() -> void:
	var shown := "Zoom %s%%" % String.num(_camera.zoom.x * 100.0, 0 if _camera.zoom.x >= 0.1 else 1)
	%Message.text = shown
	await get_tree().create_timer(ZOOM_SHOWN_SECONDS).timeout
	if %Message.text == shown:
		%Message.text = ""


## The hand tool moves the board; the pen's eraser end still erases.
func _is_left_panning() -> bool:
	return (_pan_button == MOUSE_BUTTON_LEFT or Input.is_key_pressed(KEY_SPACE)
		or (%Hand.button_pressed and not _reader.is_eraser() and not _erasing))


func _start_pan(button: MouseButton, at: Vector2) -> void:
	_pan_button = button
	_pan_from = at


func _end_pan() -> void:
	_pan_button = MOUSE_BUTTON_NONE


func _draw_with(mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var now := Time.get_ticks_usec()
	var sample := _reader.read(mouse, _board.active.get_global_transform_with_canvas().affine_inverse(), now)
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed and not _board.active.can_change():
			_say_unchangeable()
		elif _erasing:
			_erasing = button.pressed
			_board.end_action()
			_ring.visible = false
			_take_every_movement(false)
		elif button.pressed and (sample.eraser or %Eraser.button_pressed):
			_board.begin_action()
			_erasing = true
			_erased_to = sample.position
			_take_every_movement(true)
		elif button.pressed:
			_board.begin_action()
			_stroke = PenStroke.new()
			_stroke.color = _color
			_stroke.thickness = _thickness
			_board.active.add_child(_stroke)
			_take_every_movement(true)
			_stroke.add_sample(sample)
		elif _stroke != null:
			_stroke.finish()
			_take_every_movement(false)
			_stroke = null
			_board.end_action()
	elif button == null and _erasing:
		var on_screen := lerpf(ERASER_SMALL, ERASER_LARGE, sample.pressure)
		_board.erase(_erased_to, sample.position, on_screen / _camera.zoom.x)
		_erased_to = sample.position
		_ring.show_at(mouse.position, on_screen)
	elif button == null and _stroke != null:
		_stroke.add_sample(sample)


## Godot joins quick movements of the pen into one for each frame, which makes corners in
## a curve. That holds for all of Minerva, so it is only switched off during a stroke.
func _take_every_movement(on: bool) -> void:
	if on:
		_joined_before = Input.use_accumulated_input
		Input.use_accumulated_input = false
	else:
		Input.use_accumulated_input = _joined_before


func _exit_tree() -> void:
	if _is_drawing():
		_take_every_movement(false)


func _is_idle() -> bool:
	return (_stroke == null and not _erasing and _moving == null and _framing == null and not _objects.is_busy()
		and not _figures.is_busy() and not _typing.visible and not _smudge.is_busy() and not %Area.is_busy()
		and not _inside.is_busy() and not %Masks.is_busy() and not %ExtendFrame.is_dragging())


func _on_clear_pressed() -> void:
	if _is_idle():
		_board.clear()


func _on_fit_pressed() -> void:
	_camera.show_area(_board.area())
	_show_zoom()


func _on_hand_toggled(on: bool) -> void:
	%Board.mouse_default_cursor_shape = CURSOR_DRAG if on else CURSOR_ARROW


## A tap chooses the hand tool. A drag moves the board and keeps the tool in use.
func _on_hand_button_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var button := mouse as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_button_from = mouse.position
			_button_dragged = false
			_tool_before = %Hand.button_group.get_pressed_button()
		elif _button_dragged:
			_button_dragged = false
			_end_pan()
			_tool_before.set_pressed.call_deferred(true)
		elif _tool_before == %Hand:
			# A tap on the hand in use puts it away.
			%ToolMenu.go_back.call_deferred()
	elif mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if not _button_dragged and mouse.position.distance_to(_button_from) > DRAG_STARTS:
			_button_dragged = true
			_start_pan(MOUSE_BUTTON_LEFT, _button_from)
		if _button_dragged:
			_camera.pan(mouse.position - _pan_from)
			_pan_from = mouse.position


## A tap goes to 100%. A drag zooms around the middle: right is closer, left further.
func _on_zoom_button_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouse
	if mouse == null:
		return
	var button := mouse as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_button_from = mouse.position
			_pan_from = mouse.position
			_button_dragged = false
		elif not _button_dragged:
			_zoom(_view.size * 0.5, 1.0 / _camera.zoom.x)
	elif mouse.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_button_dragged = _button_dragged or mouse.position.distance_to(_button_from) > DRAG_STARTS
		if _button_dragged:
			_zoom(_view.size * 0.5, exp((mouse.position.x - _pan_from.x) * ZOOM_PER_PIXEL))
			_pan_from = mouse.position


## While the picker is open the chosen objects only show the colour. Closing it
## changes them once, so that Undo needs one step.
func _on_color_picked(color: Color) -> void:
	if _typing.visible:
		_typing.ink = color
		return
	if _paint == "color":
		_color = color
	_picked = color
	for item: BoardItem in _objects.chosen:
		if _paint in item:
			if item not in _colors_before:
				_colors_before[item] = item.get(_paint)
			item.set(_paint, color)


func _on_picker_closed() -> void:
	if _typing.visible:
		_typing.grab_focus()
	if _colors_before.is_empty():
		if _paint == "fill" and _objects.chosen.is_empty():
			_figures.fill = %FillColor.color
		return
	for item: BoardItem in _colors_before:
		item.set(_paint, _colors_before[item])
	_colors_before.clear()
	_choose_color(_picked, _paint)


## Colours what is chosen; without anything chosen, the next strokes or texts. A shape
## has a "color" for its line, a "fill" and an "ink" for its text.
func _choose_color(color: Color, paint: String = "color") -> void:
	if color == Color.TRANSPARENT:
		color = Color(1.0, 1.0, 1.0, 0.0) # See-through black stands for the colour of the line.
	if paint == "color":
		_color = color
	elif paint == "fill":
		_figures.fill = color
	if _typing.visible:
		_typing.ink = color
		_typing.grab_focus()
	elif _objects.chosen.any(func(item: BoardItem) -> bool: return paint in item):
		_objects.change_chosen(func(item: BoardItem) -> BoardItem:
			var painted := item.copy(Transform2D.IDENTITY, 1.0)
			if paint in item:
				painted.set(paint, color)
			return painted)
	%Message.text = ""
	_show_look()


# What Minerva asks of a panel.

func _on_panel_undo_request() -> bool:
	if %PoseEditor.visible:
		return %PoseEditor.undo()
	if not _is_idle() or not _board.undo():
		return false
	_outline.visible = false
	return true


func _on_panel_redo_request() -> bool:
	if %PoseEditor.visible:
		return %PoseEditor.redo()
	if not _is_idle() or not _board.redo():
		return false
	_outline.visible = false
	return true


## For the file and for the project alike.
func _on_panel_save_request() -> Dictionary:
	if _typing.visible:
		_typing.finish()
	return _board.file.pack(_board, {"at": _camera.position, "zoom": _camera.zoom.x})


func _on_panel_load_request(state: Dictionary) -> void:
	if not _on_panel_restore_project_state(state):
		push_error(%Message.text)


## Only a board that could be read whole takes the place of the one that is there.
func _on_panel_restore_project_state(state: Dictionary) -> bool:
	var file := BoardFile.new()
	var found := file.unpack(state)
	if "error" in found:
		%Message.text = "This board could not be opened: %s." % found.error
		return false
	_is_restoring = true
	%Area.set_area(null)
	_objects.choose_one(null)
	_board.replace_all(found.layers, found.active, file)
	_board.follow()
	_board.forget_history()
	if found.more is Dictionary and "at" in found.more and "zoom" in found.more:
		_camera.show_place(found.more.at, found.more.zoom)
	_is_restoring = false
	return true


func _on_panel_export_image() -> Image:
	if _typing.visible:
		_typing.finish()
	var part := _board.area()
	if not part.has_area():
		return Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	var items: Array[BoardItem] = []
	for layer: PenLayer in _board.get_children():
		for item: BoardItem in layer.get_children() if layer.visible else []:
			if item.is_ink():
				items.append(item)
	var size_wanted := Vector2i((part.size / _pixel_for(items, part)).round()).max(Vector2i.ONE)
	return _pictures.shoot_now(part, size_wanted)


func _on_panel_open_image(picture: Image, _title: String) -> bool:
	# A larger one would be saved over the file smaller than it was.
	if picture == null or picture.is_empty() or maxi(picture.get_width(), picture.get_height()) > BoardArea.LARGEST:
		return false
	_is_restoring = true
	_board.replace_all([] as Array[PenLayer], 0, BoardFile.new())
	_insert([_as_picture(picture.duplicate())], _view.size * 0.5)
	_board.forget_history()
	_is_restoring = false
	return true


func _on_panel_insert_image(picture: Image, _title: String) -> bool:
	if picture == null or picture.is_empty() or not _is_idle() or not _board.active.can_change():
		return false
	_insert([_as_picture(picture.duplicate())], _view.size * 0.5)
	return true


func _on_panel_create_note_request(ctx: Dictionary) -> Variant:
	if ctx.get("kind") == "image":
		return null
	var picture := _on_panel_export_image()
	if not _board.area().has_area():
		picture.resize(512, 512)
	# White ink on nothing would be lost on whoever shows it on white, as chat models may.
	var paper := Image.create_empty(picture.get_width(), picture.get_height(), false, Image.FORMAT_RGBA8)
	paper.fill(RenderingServer.get_default_clear_color())
	paper.blend_rect(picture, Rect2i(Vector2i.ZERO, picture.get_size()), Vector2i.ZERO)
	return {"kind": "image", "image": paper}
