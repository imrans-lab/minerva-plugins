extends VBoxContainer

signal content_changed

const GfxLayerV2 = preload("GfxLayerV2.gd")
const _DrawingToolScript: Script = preload("DrawingTool.gd")

const CANVAS_SIZE := Vector2i(320, 240)
const STATE_VERSION := 1

@onready var _layer: GfxLayerV2 = %LayerV2
@onready var _status: Label = %Status
@onready var _undo_button: Button = %Undo
@onready var _redo_button: Button = %Redo

var _tool: Node = _DrawingToolScript.new()
var _refused_state: Dictionary
var _editing_locked := false
var _undo: RefCounted
var _redo: RefCounted


func _ready() -> void:
	_layer.type = GfxLayerV2.Type.DRAWING
	_layer.outline_visible = false
	_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_layer.center_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.custom_minimum_size = CANVAS_SIZE
	add_child(_tool)
	_tool.layer = _layer
	_tool.rendering_failed.connect(_show_rendering_failure)
	_tool.stroke_changed.connect(func() -> void: content_changed.emit())
	_tool.stroke_committed.connect(_record_stroke)
	_layer.gui_input.connect(_on_canvas_input)
	_undo_button.pressed.connect(_undo_stroke)
	_redo_button.pressed.connect(_redo_stroke)
	var blank := Image.create(CANVAS_SIZE.x, CANVAS_SIZE.y, false, Image.FORMAT_RGBA8)
	blank.fill(Color.WHITE)
	_layer.image = blank


func _on_panel_loaded(_context: Dictionary) -> void:
	_tool.shader_path = get_script().resource_path.get_base_dir().path_join("brush_stroke_compute.glsl")


func _on_panel_save_request() -> Dictionary:
	if _editing_locked:
		return _refused_state.duplicate(true)
	var raster: Image = _tool.snapshot_image()
	return {
		"version": STATE_VERSION,
		"layer_png": Marshalls.raw_to_base64(raster.save_png_to_buffer()),
	}


func _on_panel_load_request(state: Dictionary) -> void:
	_tool.cancel_stroke()
	_undo = null
	_redo = null
	var version: Variant = state.get("version")
	var png: Variant = state.get("layer_png")
	# Native file opens add file_path as a host hint. It is not part of the raster.
	var state_fields := state.size() - int(state.get("file_path") is String)
	if not (version is int or version is float) or version != STATE_VERSION or state_fields != 2:
		_refuse(state, "This version of the Graphics plugin cannot read the saved state.")
		return
	if not png is String or png.is_empty():
		_refuse(state, "The saved raster is missing.")
		return
	var raster := Image.new()
	if raster.load_png_from_buffer(Marshalls.base64_to_raw(png)) != OK or raster.get_size() != CANVAS_SIZE:
		_refuse(state, "The saved raster could not be read.")
		return
	raster.convert(Image.FORMAT_RGBA8)
	_layer.image = raster
	_refused_state.clear()
	_editing_locked = false
	_status.hide()
	_update_edit_controls()


func _refuse(state: Dictionary, reason: String) -> void:
	_refused_state = state.duplicate(true)
	_editing_locked = true
	_layer.image = null
	_layer.texture_rect.texture = null
	_status.text = reason + " Editing is locked."
	_status.show()
	_update_edit_controls()


func _on_canvas_input(event: InputEvent) -> void:
	if not _editing_locked and _tool.handle_input_event(event):
		_layer.accept_event()


func _record_stroke(command: RefCounted) -> void:
	_undo = command
	_redo = null
	_status.hide()
	_update_edit_controls()
	content_changed.emit()


func _undo_stroke() -> void:
	if _undo == null or _editing_locked:
		return
	_tool.cancel_stroke()
	_undo.undo()
	_redo = _undo
	_undo = null
	_update_edit_controls()
	content_changed.emit()


func _redo_stroke() -> void:
	if _redo == null or _editing_locked:
		return
	_tool.cancel_stroke()
	_redo.redo()
	_undo = _redo
	_redo = null
	_update_edit_controls()
	content_changed.emit()


func _update_edit_controls() -> void:
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE if _editing_locked else Control.MOUSE_FILTER_STOP
	_undo_button.disabled = _editing_locked or _undo == null
	_redo_button.disabled = _editing_locked or _redo == null


func _show_rendering_failure() -> void:
	_status.text = "The GPU brush is unavailable."
	_status.show()
