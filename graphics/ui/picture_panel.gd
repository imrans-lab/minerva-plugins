extends PanelContainer
## Asks for pictures as the graphics editor v2 did: words, a workflow, three numbered
## images, and one button each for a new picture and for an edit. Nothing is guessed from
## what is chosen on the board; the images are what one put into them.

const BoardArea = preload("board_area.gd")
const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardPose = preload("board_pose.gd")
const BoardShot = preload("board_shot.gd")
const IconTexture = preload("icon_texture.gd")
const MaskTool = preload("mask_tool.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const PicturePanel = preload("picture_panel.gd")
const PicturePrompt = preload("picture_prompt.gd")
const PictureSettings = preload("picture_settings.gd")
const PictureSlot = preload("picture_slot.gd")
const ShotContent = preload("shot_content.gd")

signal make_wanted(is_edit: bool)
## A tap on the board, a file or a person is to become this image.
signal pick_wanted(index: int)
signal load_wanted(index: int)
signal pose_wanted(index: int)
## One wants to draw the mask of image 1.
signal mask_wanted
signal mask_unwanted
signal shape_wanted(shot: BoardShot, shape: int)

const MOST: int = 3
const SIZES: Array[Vector2i] = [Vector2i(1024, 1024), Vector2i(1344, 768), Vector2i(832, 1152)]
const WIDEST: float = 520.0
const THUMBNAIL: Vector2 = Vector2(64.0, 44.0)
## In a narrower pane the rows leave out what one can do without.
const NARROW: float = 420.0
const SMALL_THUMBNAIL: Vector2 = Vector2(44.0, 44.0)
## The generator sees this many times the size of the mask, to know what is around it.
const AROUND: float = 2.5
## Wait this long after a change on the board before the thumbnails follow.
const REST: float = 0.3

## null where an image is empty.
var slots: Array[PictureSlot] = [null, null, null]
var board: PenBoard = null
var camera: BoardCamera = null
## Is nothing else going on that needs the board or its camera?
var is_idle: Callable = func() -> bool: return true
## Room that the bar above needs.
var above: float = 44.0:
	set(value):
		above = value
		_fit()
var is_shooting: bool = false
var is_busy: bool = false:
	set(value):
		is_busy = value
		show_state()

var settings: PictureSettings = PictureSettings.new()
var _shot_id: int = 0
## The words that came with the shot; one's own are never replaced.
var _shot_words: String = ""
var _size_was_chosen: bool = false
var _rows: Array[Dictionary] = []
var _rest: Timer = Timer.new()
var _mask_row: Dictionary = {}
var _was_masking: bool = false


func _ready() -> void:
	%PictureClose.pressed.connect(hide)
	settings.visible = false
	%PictureAdvanced.add_sibling(settings)
	%AdvancedSwitch.toggled.connect(func(on: bool) -> void: settings.visible = on)
	for i: int in MOST:
		_rows.append(_make_row(i))
		if i == 0:
			_mask_row = _make_mask_row()
	for look: String in ["normal", "focus"]:
		var with_room := %PictureWords.get_theme_stylebox(look).duplicate() as StyleBox
		with_room.content_margin_right = 48.0 # For the history button.
		%PictureWords.add_theme_stylebox_override(look, with_room)
	%PictureHistory.picked.connect(func(words: String) -> void:
		%PictureWords.text = words
		show_state())
	%PictureWords.text_changed.connect(show_state)
	%PictureWorkflow.item_selected.connect(func(_index: int) -> void: _use_workflow())
	%PictureSize.item_selected.connect(func(index: int) -> void:
		if shot() != null:
			shape_wanted.emit(shot(), index)
		else:
			_size_was_chosen = true)
	%PictureGenerate.pressed.connect(_make.bind(false))
	%PictureEdit.pressed.connect(_make.bind(true))
	_rest.one_shot = true
	_rest.wait_time = REST
	_rest.timeout.connect(refresh)
	add_child(_rest)
	visibility_changed.connect(func() -> void:
		_fit()
		if visible:
			refresh())
	(get_parent() as Control).resized.connect(_fit)
	%PictureRows.minimum_size_changed.connect(_fit)
	%PictureHint.minimum_size_changed.connect(_fit)
	_use_workflow()


func _make_row(i: int) -> Dictionary:
	var row := HBoxContainer.new()
	var title := Label.new()
	title.text = "image%d:" % (i + 1)
	row.add_child(title)
	var shown := TextureRect.new()
	shown.custom_minimum_size = THUMBNAIL
	shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var back := Panel.new()
	back.show_behind_parent = true
	back.mouse_filter = MOUSE_FILTER_IGNORE
	back.set_anchors_preset(PRESET_FULL_RECT)
	shown.add_child(back)
	row.add_child(shown)
	var buttons := {"load": _add_button(row, "", "A picture from the disk", load_wanted.emit.bind(i)),
		"pick": _add_button(row, "Pick", "Then tap a picture, a drawing, a person or a frame on the board", pick_wanted.emit.bind(i)),
		"pose": _add_button(row, "Pose", "Pose a person in 3D", pose_wanted.emit.bind(i))}
	buttons.load.icon = IconTexture.of("load.svg")
	if i == 0:
		buttons["mask"] = _add_button(row, "Mask", "Paint over the part of the picture that AI may change", mask_wanted.emit)
	var space := Control.new()
	space.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(space)
	buttons["clear"] = _add_button(row, "", "Empty this image", clear.bind(i))
	buttons.clear.icon = IconTexture.of("close.svg")
	%PictureImages.add_child(row)
	return {"row": row, "title": title, "shown": shown, "buttons": buttons}


## Below image 1, while that has a mask: the picture with the mask in red, and a switch.
func _make_mask_row() -> Dictionary:
	var row := HBoxContainer.new()
	var title := Label.new()
	title.text = "mask:"
	row.add_child(title)
	var layers: Array[TextureRect] = []
	for i: int in 2:
		var shown := TextureRect.new()
		shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shown.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		layers.append(shown)
	layers[0].custom_minimum_size = THUMBNAIL
	layers[1].set_anchors_preset(PRESET_FULL_RECT)
	layers[1].self_modulate = Color(MaskTool.RED, 0.7)
	layers[0].add_child(layers[1])
	row.add_child(layers[0])
	var says := Label.new()
	says.size_flags_horizontal = SIZE_EXPAND_FILL
	says.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(says)
	var switch := CheckButton.new()
	switch.button_pressed = true
	switch.focus_mode = FOCUS_NONE
	switch.tooltip_text = "Off: the next edit may change the whole picture. The mask stays."
	switch.toggled.connect(func(_on: bool) -> void: show_state())
	row.add_child(switch)
	_add_button(row, "Clear", "Take the red mask away", mask_unwanted.emit)
	%PictureImages.add_child(row)
	return {"row": row, "picture": layers[0], "mask": layers[1], "says": says, "switch": switch}


func _add_button(row: Control, text: String, hint: String, then: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.focus_mode = FOCUS_NONE
	button.custom_minimum_size = Vector2(44.0, 44.0)
	button.pressed.connect(then)
	row.add_child(button)
	return button


func _fit() -> void:
	if not is_node_ready():
		return
	var room := (get_parent() as Control).size
	var is_narrow := room.x < NARROW
	for row: Dictionary in _rows:
		row.title.text = "%d" % (_rows.find(row) + 1) if is_narrow else "image%d:" % (_rows.find(row) + 1)
		row.shown.custom_minimum_size = SMALL_THUMBNAIL if is_narrow else THUMBNAIL
		row.row.add_theme_constant_override("separation", 2 if is_narrow else 4)
	%WorkflowTitle.visible = not is_narrow
	offset_left = offset_right - minf(room.x - 16.0, WIDEST)
	var around: float = get_combined_minimum_size().y - %PictureScroll.get_combined_minimum_size().y
	var most := room.y + offset_bottom - above - 8.0 - around
	%PictureScroll.custom_minimum_size.y = minf(%PictureRows.get_combined_minimum_size().y, maxf(most, 80.0))


func workflow() -> PictureSettings.Workflow:
	return %PictureWorkflow.selected


func _use_workflow(chosen: int = -1) -> void:
	if chosen == workflow():
		return
	if chosen >= 0:
		%PictureWorkflow.select(chosen)
	settings.use_defaults_of(workflow())
	show_state()


func filled() -> Array[PictureSlot]:
	return slots.filter(func(slot: PictureSlot) -> bool: return slot != null)


## Image 1, when it is one picture on the board that has a mask; otherwise null.
func masked_picture() -> BoardPicture:
	if slots[0] == null or slots[0].kind != PictureSlot.Kind.THINGS:
		return null
	var there := slots[0].items(board)
	var picture := there[0] as BoardPicture if there.size() == 1 else null
	return picture if picture != null and picture.mask != null else null


## A hidden layer cannot be photographed, so an empty picture would be sent and paid for.
func has_hidden_source() -> bool:
	return filled().any(func(slot: PictureSlot) -> bool:
		return slot.kind == PictureSlot.Kind.THINGS and slot.items(board).any(func(item: BoardItem) -> bool: return not (item.get_parent() as PenLayer).visible))


func uses_mask() -> bool:
	return masked_picture() != null and _mask_row.switch.button_pressed


## It was only off for one edit.
func use_mask_again() -> void:
	_mask_row.switch.button_pressed = true


## The frame that filled the images, as long as one of them still comes from it.
func shot() -> BoardShot:
	if not filled().any(func(slot: PictureSlot) -> bool: return slot.is_of_shot()):
		return null
	return board.find(_shot_id) as BoardShot


## One image alone gives an edit that comes exactly over it, when it is on the board.
func is_single() -> bool:
	return filled().size() == 1 and slots[0] != null and slots[0].kind in [PictureSlot.Kind.FILE, PictureSlot.Kind.THINGS]


func put(index: int, slot: PictureSlot) -> void:
	slots[index] = slot
	if index == 0:
		use_mask_again()
	var others := slots.slice(1).any(func(one: PictureSlot) -> bool: return one != null)
	if others or workflow() == PictureSettings.Workflow.Z_TURBO:
		_use_workflow(PictureSettings.Workflow.FLEX)
	_choose_shape()
	show_state()
	refresh()


func clear(index: int) -> void:
	slots[index] = null
	_choose_shape()
	show_state()


## Whoever draws a mask wants that picture changed. Several images stay as they are.
func put_masked(picture: BoardPicture) -> void:
	if picture.mask != null and slots[1] == null and slots[2] == null:
		put(0, PictureSlot.of_items([picture] as Array[BoardItem]))
	else:
		show_state()


## What is chosen on the board: each picture for itself, small ones first, then all that
## is drawn, then all people. It goes where there is room, or takes the place of all.
func put_items(chosen: Array[BoardItem]) -> void:
	var pictures := chosen.filter(func(item: BoardItem) -> bool: return item is BoardPicture)
	pictures.sort_custom(func(a: BoardPicture, b: BoardPicture) -> bool: return a.box.get_area() < b.box.get_area())
	var groups: Array[Array] = []
	groups.assign(pictures.map(func(item: BoardItem) -> Array: return [item]))
	groups.append(chosen.filter(func(item: BoardItem) -> bool: return item is not BoardPicture and item is not BoardPose and item is not BoardShot))
	groups.append(chosen.filter(func(item: BoardItem) -> bool: return item is BoardPose))
	groups = groups.filter(func(group: Array) -> bool: return not group.is_empty())
	var free := range(MOST).filter(func(i: int) -> bool: return slots[i] == null)
	if free.size() < groups.size():
		slots = [null, null, null]
		free = range(MOST)
	for i: int in mini(groups.size(), MOST):
		var items: Array[BoardItem] = []
		items.assign(groups[i])
		put(free[i], PictureSlot.of_items(items))


## The images and words that make a picture of what is in the frame.
func put_shot(frame: BoardShot) -> void:
	_shot_id = frame.id
	var content := ShotContent.of(board, frame)
	var kinds := content.kinds()
	slots = [null, null, null]
	for i: int in kinds.size():
		slots[i] = PictureSlot.of_kind(kinds[i])
	_use_workflow(PictureSettings.Workflow.FLEX)
	%PictureSize.select(frame.shape())
	_write_shot_words(content)
	show_state()
	refresh()


func _write_shot_words(content: ShotContent) -> void:
	if %PictureWords.text.strip_edges() in ["", _shot_words]:
		_shot_words = PicturePrompt.write_shot(content) if not content.is_empty() else ""
		%PictureWords.text = _shot_words


## Something on the board changed.
func follow() -> void:
	if visible:
		_rest.start()


## Shows the images as they are now, and forgets those that are gone.
func refresh() -> void:
	if not visible:
		return
	if is_shooting or not is_idle.call():
		_rest.start()
		return
	_drop_gone()
	var frame := shot()
	if frame != null:
		_write_shot_words(ShotContent.of(board, frame))
	show_state()
	is_shooting = true
	var shown := slots.duplicate()
	var pictures := await shoot(false)
	is_shooting = false
	for i: int in MOST:
		if shown[i] != null and pictures[i] != null:
			var small := pictures[i].duplicate() as Image
			small.resize(128, 128, Image.INTERPOLATE_LANCZOS)
			shown[i].thumbnail = ImageTexture.create_from_image(small)
	show_state()


func _drop_gone() -> void:
	var frame := shot()
	var kinds: Array[PictureSlot.Kind] = []
	if frame != null:
		kinds = ShotContent.of(board, frame).kinds()
	for i: int in MOST:
		var slot := slots[i]
		if slot == null:
			continue
		var from_items := slot.kind in [PictureSlot.Kind.THINGS, PictureSlot.Kind.PEOPLE]
		if (from_items and slot.items(board).is_empty() or slot.is_of_shot() and slot.kind not in kinds):
			slots[i] = null


## One picture for each image, or null. For the generator a single one is `whole`.
func shoot(whole: bool) -> Array[Image]:
	var of := slots.duplicate()
	var pictures: Array[Image] = [null, null, null]
	var from_shot: Dictionary = {}
	var frame := shot()
	if frame != null:
		var content := ShotContent.of(board, frame)
		var kinds := content.kinds()
		var taken := await camera.shoot_shot(content, SIZES[frame.shape()])
		for i: int in kinds.size():
			from_shot[kinds[i]] = taken[i]
	for i: int in MOST:
		var slot := of[i] as PictureSlot
		if slot == null:
			continue
		if slot.is_of_shot():
			pictures[i] = from_shot.get(slot.kind)
		else:
			pictures[i] = await slot.shoot(camera, board, whole)
	return pictures


## A square with the mask in its middle, moved as far as needed to show no empty board
## beside the picture.
func around_mask(picture: BoardPicture) -> Rect2:
	var offset := (picture.get_parent() as PenLayer).position
	var part := picture.mask_bounds()
	var there := picture.covers()
	part.position += offset
	there.position += offset
	var side := minf(maxf(part.size.x, part.size.y) * AROUND, maxf(there.size.x, there.size.y))
	var crop := Rect2(part.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side)
	for axis: int in 2:
		crop.position[axis] = (clampf(crop.position[axis], there.position[axis], there.end[axis] - side) if there.size[axis] >= side
			else there.get_center()[axis] - side * 0.5)
	return crop


## One character and one pose alone need a picture a little higher than wide, see
## `BoardCamera.shoot_posing`.
func is_posing() -> bool:
	if filled().size() != 2 or slots[0] == null or slots[1] == null:
		return false
	var look := slots[0].items(board)
	return (slots[0].kind == PictureSlot.Kind.THINGS and look.size() == 1 and look[0] is BoardPicture
		and BoardArea.paper_of((look[0] as BoardPicture).image).a > 0.0
		and slots[1].kind == PictureSlot.Kind.PEOPLE and slots[1].items(board).size() == 1)


## The shape of the largest picture, until one chooses another.
func _choose_shape() -> void:
	if _size_was_chosen or shot() != null:
		return
	var largest := Vector2.ONE
	for slot: PictureSlot in filled():
		var size := slot.box(board).size if slot.kind == PictureSlot.Kind.THINGS else Vector2.ZERO
		if size.x * size.y > largest.x * largest.y:
			largest = size
	%PictureSize.select(2 if is_posing() else BoardShot.shape_of(largest))


## For a picture of this shape: about a million pixels, in the steps the generator knows.
static func pixels_for(shape: Vector2) -> Vector2i:
	var scale := 1024.0 / sqrt(shape.x * shape.y)
	return Vector2i((shape * scale / 64.0).round()).clamp(Vector2i.ONE * 6, Vector2i.ONE * 32) * 64


func pixels() -> Vector2i:
	return SIZES[%PictureSize.selected]


## What is said to the generator about a pose besides one's own words, or "". It would draw
## the skeleton, or take over its colours.
func added_words() -> String:
	if "skeleton" in %PictureWords.text.to_lower():
		return ""
	for i: int in MOST:
		if slots[i] != null and slots[i].gives_pose():
			var people := slots[i].items(board).size() if slots[i].kind == PictureSlot.Kind.PEOPLE else 1
			return PicturePrompt.about_pose(i + 1, people)
	return ""


func _make(is_edit: bool) -> void:
	%PictureHistory.remember(%PictureWords.text)
	make_wanted.emit(is_edit)


## Why Edit cannot be used, or "".
func _hindrance() -> String:
	if workflow() == PictureSettings.Workflow.Z_TURBO:
		return "Z-Turbo works from the words alone."
	for i: int in MOST - 1:
		if slots[i] == null and slots.slice(i + 1).any(func(slot: PictureSlot) -> bool: return slot != null):
			return "image%d is empty." % (i + 1)
	if uses_mask():
		if filled().size() > 1:
			return "A mask works with image1 alone. Empty the others, or switch the mask off."
		if workflow() != PictureSettings.Workflow.QWEN:
			return "Only Qwen keeps to a mask. Choose it, or switch the mask off."
	elif workflow() == PictureSettings.Workflow.QWEN and filled().size() > 1:
		return "Qwen edits one image. Qwen 2511 Flex takes three."
	return ""


func show_state() -> void:
	if not is_node_ready() or board == null:
		return
	var picture := masked_picture()
	if uses_mask() != _was_masking:
		_was_masking = not _was_masking
		if _was_masking:
			_use_workflow(PictureSettings.Workflow.QWEN)
		elif workflow() == PictureSettings.Workflow.QWEN:
			_use_workflow(PictureSettings.Workflow.FLEX)
	_mask_row.row.visible = picture != null
	_mask_row.picture.texture = picture.texture() if picture != null else null
	_mask_row.mask.texture = picture.mask_texture() if picture != null else null
	_mask_row.mask.visible = _mask_row.switch.button_pressed
	_mask_row.says.text = "Only the red part will change" if uses_mask() else "Ignored for the next edit"
	var knows_images := workflow() != PictureSettings.Workflow.Z_TURBO
	%PictureImages.visible = knows_images
	for i: int in MOST:
		var slot := slots[i]
		var shown: TextureRect = _rows[i].shown
		shown.texture = slot.thumbnail if slot != null else null
		shown.tooltip_text = PictureSlot.NAMES[slot.kind] if slot != null else "Empty"
		_rows[i].buttons.clear.disabled = slot == null
	_rows[0].buttons.mask.disabled = slots[0] != null and not (slots[0].ids.size() == 1 and board.find(slots[0].ids[0]) is BoardPicture)
	var why_not := _hindrance()
	# There is always one, or the buttons would jump when it comes.
	var hint := why_not if why_not != "" else "Generate uses only the words, Edit also the images."
	if why_not == "" and not filled().is_empty():
		hint = ("The change comes on a layer of its own. The rest of the picture stays." if uses_mask()
			else "Edit puts the new picture exactly over image1, on a layer of its own." if is_single() and slots[0].kind != PictureSlot.Kind.FILE
			else "Edit makes a new picture from the words and the images.")
		if added_words() != "":
			hint += " Added to your words: “%s”" % added_words()
	%PictureHint.text = hint
	# For a square picture the generator copies the characters and forgets the scene.
	%PictureSize.set_item_disabled(0, shot() != null)
	var is_stopped: bool = is_busy or %PictureWords.text.strip_edges() == ""
	%PictureGenerate.disabled = is_stopped
	# With a mask there is one button only. Generate would forget the picture and the mask.
	%PictureGenerate.visible = not uses_mask()
	%PictureEdit.text = "Update" if uses_mask() else "Edit"
	%PictureWords.placeholder_text = ("What should change in the red part? For example: replace the castle by a windmill." if uses_mask()
		else "type prompt to generate image here ...")
	%PictureEdit.disabled = is_stopped or why_not != "" or slots[0] == null
	%PictureLeft.text = "Making…" if is_busy else ""
