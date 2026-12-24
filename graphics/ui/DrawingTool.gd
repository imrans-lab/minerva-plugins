extends "BaseTool.gd"

signal stroke_changed
signal stroke_committed(command: RefCounted)
signal rendering_failed

# The packaged host can load dependencies as distinct script instances.
const _RendererScript: Script = preload("GPUBrushRenderer.gd")
const _UndoScript: Script = preload("GraphicsEditorUndo.gd")

const BRUSH_COLOR := Color(0.58, 0.19, 0.93)
const BRUSH_SIZE := 14.0
const PREVIEW_INTERVAL_MS := 16

var layer: Control
var shader_path: String
var _gpu_renderer: RefCounted
var _stroke: RefCounted
var _last_drawing_position: Vector2
var _last_preview_msec: int


func handle_input_event(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_start_stroke(event.position)
			return true
	if event is InputEventMouseMotion and _stroke != null:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_end_stroke(_last_drawing_position)
			return false
		_add_stroke_point(event.position)
		return true
	return false


# The layer gets the press through GUI hit testing. Once drawing starts, the
# release belongs to this stroke even when the pointer has left the layer.
func _input(event: InputEvent) -> void:
	if _stroke == null or not event is InputEventMouseButton:
		return
	if event.button_index != MOUSE_BUTTON_LEFT or event.pressed:
		return
	var local_pos: Vector2 = layer.get_global_transform_with_canvas().affine_inverse() * event.position
	_end_stroke(local_pos.clamp(Vector2.ZERO, layer.size))


func snapshot_image() -> Image:
	if _stroke != null:
		_update_visual_preview()
	return layer.image


func cancel_stroke() -> void:
	if _stroke != null:
		_stroke.undo()
		_stroke = null
	_gpu_renderer = null


func _start_stroke(pos: Vector2) -> void:
	if _stroke != null:
		_end_stroke(_last_drawing_position)
	_gpu_renderer = _RendererScript.new(shader_path)
	if not _gpu_renderer.initialize_buffers(layer.image):
		if not _gpu_renderer.compile_issue.is_empty():
			push_warning(_gpu_renderer.compile_issue)
		_gpu_renderer = null
		rendering_failed.emit()
		return
	_stroke = _UndoScript.DrawStrokeCommand.new(layer)
	_last_drawing_position = pos
	_last_preview_msec = Time.get_ticks_msec()
	_draw_brush_stamp(pos)
	stroke_changed.emit()


func _add_stroke_point(pos: Vector2) -> void:
	_draw_continuous_line(_last_drawing_position, pos)
	_last_drawing_position = pos
	if Time.get_ticks_msec() - _last_preview_msec >= PREVIEW_INTERVAL_MS:
		if _update_visual_preview():
			stroke_changed.emit()
		_last_preview_msec = Time.get_ticks_msec()


func _end_stroke(pos: Vector2) -> void:
	_draw_continuous_line(_last_drawing_position, pos)
	if _update_visual_preview():
		_commit_visible_stroke()


func _commit_visible_stroke() -> void:
	var command: RefCounted = _stroke
	command.finalize_stroke()
	_stroke = null
	_gpu_renderer = null
	stroke_committed.emit(command)


func _draw_continuous_line(start_pos: Vector2, end_pos: Vector2) -> void:
	var distance := start_pos.distance_to(end_pos)
	var step_size := maxf(1.0, BRUSH_SIZE * 0.15)
	var steps := maxi(1, ceili(distance / step_size))
	for i in range(1, steps + 1):
		var t := float(i) / steps
		_draw_brush_stamp(start_pos.lerp(end_pos, t))


func _draw_brush_stamp(pos: Vector2) -> void:
	_gpu_renderer.draw_brush_stamp(pos, ceili(BRUSH_SIZE * 0.5), BRUSH_COLOR)


func _update_visual_preview() -> bool:
	_gpu_renderer.composite_stroke_to_output()
	var output: Image = _gpu_renderer.get_output_image()
	if output == null:
		_commit_visible_stroke()
		rendering_failed.emit()
		return false
	layer.image = output
	return true
