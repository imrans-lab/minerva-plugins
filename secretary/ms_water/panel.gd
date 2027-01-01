extends Control

signal request(channel: String, payload: Dictionary, reply_id: String)

const MsWater = preload("scripts/ms_water.gd")
const MsWaterIdle = preload("scripts/ms_water_idle.gd")
const BodyArm = preload("scripts/body_arm.gd")
const FaceLayout = preload("assets/face_layout.gd")
const Lines = preload("scripts/ms_water_lines.gd")
const JsonNumbers = preload("scripts/json_numbers.gd")

const FIGURE_ASPECT: float = 2.0 / 3.0
const IDLE_INTERVAL: float = 1.0 / 15.0
const PERFORMANCE_INTERVAL: float = 1.0 / 30.0
const MINIMIZED_POLL_INTERVAL: float = 0.2
const SPEECH_CHANNEL := "capability:host.chat.view_speech"
const SPEECH_PAPER := Color.WHITE
const SPEECH_INK := Color("#141626")
const HUMAN_PAPER := Color("#e8f1ff")
const HUMAN_INK := Color("#1e2a3a")
const GRIP := BodyArm.BUTT_OUT
const SECOND_GRIP := 1.3
const POINTER_SCALE := Transform3D(Vector3(3.0 / 2.4, 0.0, 0.0), Vector3.UP, Vector3.BACK, Vector3.ZERO)

@onready var _viewport: SubViewport = $Viewport
@onready var _stage: Node3D = $Viewport/Stage
@onready var _character: MsWater = $Viewport/Stage/MsWater
@onready var _idle: MsWaterIdle = $Viewport/Stage/Idle
@onready var _pointer: Node3D = $Viewport/Stage/Pointer
@onready var _camera: Camera3D = $Viewport/Camera
@onready var _image: TextureRect = $Frame/Square/Image
@onready var _clock: Timer = $Clock

var _suspended := true
var _draw_interval: float = IDLE_INTERVAL
var _figure: Control
var _speech_box: PanelContainer
var _answer_text: RichTextLabel
var _status: Label
var _human_box: PanelContainer
var _human_text: RichTextLabel
var _tail: Control
var _font := SystemFont.new()
var _mouth_at := Vector2.ZERO
var _side_by_side := false

var _answer := ""
var _waiting_for_voice := false
var _voice_request := 0
var _speech_turn := -1
var _line: Lines.Sentence
var _timing: Lines.Timing
var _page_line := 0


func _ready() -> void:
	_character.body.idle_preview_interval = IDLE_INTERVAL
	_figure = $Frame
	_image.texture = _viewport.get_texture()
	_image.mouse_filter = Control.MOUSE_FILTER_STOP
	_image.gui_input.connect(_on_figure_input)
	_build_bubbles()
	resized.connect(_layout)
	_layout()
	_sync_visibility()


func _build_bubbles() -> void:
	_font.font_names = PackedStringArray(["Nunito", "Comic Neue", "Verdana", "Ubuntu", "DejaVu Sans"])
	_font.font_weight = 700
	_speech_box = _bubble("ReplyBubble", SPEECH_PAPER, SPEECH_INK, 28, 3, 22, 14)
	var reply := VBoxContainer.new()
	_speech_box.add_child(reply)
	_answer_text = _text(SPEECH_INK, 21)
	reply.add_child(_answer_text)
	_status = Label.new()
	_status.add_theme_font_override("font", _font)
	_status.add_theme_color_override("font_color", SPEECH_INK)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reply.add_child(_status)
	_human_box = _bubble("QuestionBubble", HUMAN_PAPER, HUMAN_INK, 14, 2, 16, 10)
	_human_text = _text(HUMAN_INK, 17)
	_human_box.add_child(_human_text)
	_tail = Control.new()
	_tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tail.draw.connect(_draw_tail)
	add_child(_tail)
	_speech_box.hide()
	_human_box.hide()


func _bubble(node_name: String, paper: Color, ink: Color, radius: int, border: int,
		horizontal: float, vertical: float) -> PanelContainer:
	var box := PanelContainer.new()
	box.name = node_name
	var style := StyleBoxFlat.new()
	style.bg_color = paper
	style.border_color = ink
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	style.content_margin_left = horizontal
	style.content_margin_right = horizontal
	style.content_margin_top = vertical
	style.content_margin_bottom = vertical
	box.add_theme_stylebox_override("panel", style)
	add_child(box)
	return box


func _text(ink: Color, points: int) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	label.selection_enabled = true
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("normal_font", _font)
	label.add_theme_font_size_override("normal_font_size", points)
	label.add_theme_color_override("default_color", ink)
	return label


func _layout() -> void:
	var gutter := minf(size.x * 0.05, 22.0)
	var width := maxf(0.0, size.x - 2.0 * gutter)
	var human_width := minf(width, 640.0)
	var human_limit := minf(size.y * 0.18, 128.0)
	var human_height := 0.0
	if _human_box.visible:
		human_height = minf(human_limit, _text_height(_human_text.text, human_width - 32.0, 17) + 22.0)
	_human_box.position = Vector2(size.x - gutter - human_width, size.y - gutter - human_height)
	_human_box.size = Vector2(human_width, human_height)
	var stage_height := size.y - 2.0 * gutter
	if _human_box.visible:
		stage_height -= human_height + gutter
	_side_by_side = size.x >= 610.0
	var max_height: float
	var answer_width: float
	if _side_by_side:
		var figure_width := minf(width * 0.50, stage_height * 0.72)
		_figure.position = Vector2(size.x - gutter - figure_width, gutter)
		_figure.size = Vector2(figure_width, stage_height)
		answer_width = width - figure_width - 12.0
		max_height = stage_height * 0.72
	else:
		var figure_height := stage_height * 0.64 if _speech_box.visible else stage_height
		_figure.position = Vector2(size.x * 0.11, gutter * 0.45)
		_figure.size = Vector2(size.x * 0.85, figure_height)
		answer_width = width
		max_height = stage_height - figure_height
	var height := 0.0
	if _answer_text.visible:
		height += _text_height(_answer, answer_width - 48.0, 21)
	if _status.visible:
		height += _text_height(_status.text, answer_width - 48.0, 16) + 5.0
	height = minf(max_height, height + 30.0)
	var y := gutter + stage_height * 0.38 - height * 0.5 if _side_by_side else _figure.get_rect().end.y
	_speech_box.position = Vector2(gutter, maxf(gutter, y))
	_speech_box.size = Vector2(answer_width, height)
	# Render at the figure's displayed size. The texture stays at the camera's aspect ratio.
	var figure_height_pixels := maxi(3, roundi(minf(_figure.size.y, _figure.size.x / FIGURE_ASPECT)))
	var figure_width_pixels := maxi(2, roundi(figure_height_pixels * FIGURE_ASPECT))
	_viewport.size = Vector2i(figure_width_pixels, figure_height_pixels)
	_update_mouth_anchor()
	_tail.queue_redraw()


func _text_height(text: String, width: float, points: int) -> float:
	var paragraph := TextParagraph.new()
	paragraph.width = maxf(1.0, width)
	paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	paragraph.add_string(text, _font, points)
	return paragraph.get_size().y + 2.0 * paragraph.get_line_count()


func _draw_tail() -> void:
	if not _speech_box.visible or not _answer_text.visible:
		return
	var rect := _speech_box.get_rect()
	var start: Vector2
	var end: Vector2
	if _side_by_side:
		var y := clampf(_mouth_at.y, rect.position.y + 21.0, rect.end.y - 21.0)
		start = Vector2(rect.end.x - 5.0, y - 9.0)
		end = Vector2(rect.end.x - 5.0, y + 9.0)
	else:
		var x := clampf(_mouth_at.x - _image.size.x * 0.32, rect.position.x + 27.0, rect.end.x - 27.0)
		start = Vector2(x - 9.0, rect.position.y + 5.0)
		end = Vector2(x + 9.0, rect.position.y + 5.0)
	var base := (start + end) * 0.5
	var aim := _mouth_at.move_toward(base, _image.size.x * 0.13)
	var tip := base.move_toward(aim, 96.0)
	if (tip - base).length_squared() < 16.0:
		return
	_tail.draw_colored_polygon(PackedVector2Array([start, tip, end]), SPEECH_PAPER)
	_tail.draw_polyline(PackedVector2Array([start, tip, end]), SPEECH_INK, 3.0, true)


func _update_mouth_anchor() -> void:
	var mouth: Vector3 = FaceLayout.FACE_PLACES["mouth"][0]
	var projected := _camera.unproject_position(_character.face.head_mesh.to_global(mouth))
	var texture_size := Vector2(_viewport.size)
	var scale_to_fit := minf(_image.size.x / texture_size.x, _image.size.y / texture_size.y)
	var draw_size := texture_size * scale_to_fit
	var anchor := _image.global_position - global_position + (_image.size - draw_size) * 0.5 + projected * scale_to_fit
	if not anchor.is_equal_approx(_mouth_at):
		_mouth_at = anchor
		if _speech_box.visible:
			_tail.queue_redraw()


func _hold_pointer() -> void:
	var body := _character.body
	var primary := body.limbs.left
	var other := body.limbs.right
	primary.rod_in_hand = primary.designed_rod_in_hand()
	var grip_at := body.floor_pivot + Vector3(0.5, -2.7, 0.95)
	var frame := primary.rod_frame(grip_at, GRIP, Vector3(-0.77, 0.64, 0.1), Vector3.FORWARD)
	var hold := BodyArm.Hold.new(frame, true, Vector3(0.6, -1.0, -0.3), GRIP)
	hold.her = true
	hold.on_chest = true
	_close_hand(primary, hold)
	body.pose_now()
	var chest := body.bones.moved(body.bones.find("Chest"))
	var rod := chest.affine_inverse() * primary.moved_hand() * primary.rod_in_hand
	other.rod_in_hand = other.designed_rod_in_hand() * Transform3D(Basis.IDENTITY, Vector3(GRIP - SECOND_GRIP, 0.0, 0.0))
	var best := INF
	var best_hold: BodyArm.Hold
	for step: int in range(16):
		var other_palm := Vector3.FORWARD.rotated(rod.basis.x.normalized(), TAU * float(step) / 16.0)
		var other_frame := other.rod_frame(rod * Vector3(SECOND_GRIP, 0.0, 0.0), SECOND_GRIP, rod.basis.x, other_palm)
		var other_hold := BodyArm.Hold.new(other_frame, true, Vector3(-0.6, -1.0, -0.2), SECOND_GRIP)
		other_hold.on_chest = true
		var reached := chest.affine_inverse() * other.rod_for(other_hold, body.own_frame())
		var miss := (reached * Vector3(3.0, 0.0, 0.0)).distance_to(rod * Vector3(3.0, 0.0, 0.0))
		miss += (reached.basis.y.normalized() - rod.basis.y.normalized()).length() * 0.1
		if miss < best:
			best = miss
			best_hold = other_hold
	_close_hand(other, best_hold)
	body.pose_now()
	# This pose is fixed in chest space. Keep the solved rotations as she breathes.
	_close_hand(primary, primary.current_hold())
	_close_hand(other, other.current_hold())
	_update_pointer()


func _close_hand(arm: BodyArm, hold: BodyArm.Hold) -> void:
	arm.hold_from = hold
	arm.hold_to = hold
	arm.hold_blend = 1.0
	arm.hold_weight = 1.0
	arm.grip = 1.0


func _update_pointer() -> void:
	var body := _character.body
	var arm := body.limbs.left
	_pointer.global_transform = body.skeleton.global_transform * arm.moved_hand() * arm.rod_in_hand * POINTER_SCALE


func on_left_chat(event: Dictionary) -> void:
	match str(event.get("kind")):
		"restore":
			_finish_speech()
			_show_question(str(event.get("question", "")))
			var thinking: bool = event.get("thinking", false)
			var error := str(event.get("error", ""))
			_show_answer("" if thinking or not error.is_empty() else Lines.readable_answer(str(event.get("answer", ""))), false)
			_show_status("Thinking…" if thinking else error)
		"started":
			_finish_speech()
			_show_answer("", false)
			_show_question(str(event.get("question", "")))
			_show_status("Thinking…")
		"finished":
			var error := str(event.get("error", ""))
			var reply := Lines.readable_answer(str(event.get("answer", ""))) if error.is_empty() else ""
			var speak: bool = not reply.strip_edges().is_empty() and event.get("outcome") == "ok"
			_show_answer(reply, speak)
			_show_status("Thinking…" if speak else error)
			if speak:
				var turn_token: int = event.get("turn_token", -1)
				_request_speech(turn_token)
		"speech_started":
			var timings: Dictionary = event.get("timings", {})
			_start_speech(JsonNumbers.number(event.get("seconds"), 0.0), timings)
		"speech_position":
			var paused: bool = event.get("paused", false)
			_animate_speech(JsonNumbers.number(event.get("seconds"), 0.0), paused)
		"speech_ended":
			if not _waiting_for_voice and _timing == null:
				return
			var message := str(event.get("error", ""))
			if message.is_empty():
				_finish_speech()
				_show_status("")
			else:
				_report_speech_error(message)


func _show_question(text: String) -> void:
	_human_text.text = "You said:\n" + text
	_human_text.scroll_to_line(0)
	_human_box.visible = not text.is_empty()


func _show_answer(text: String, waiting: bool) -> void:
	_answer = text
	_waiting_for_voice = waiting
	_answer_text.text = text
	_answer_text.visible_characters = 0 if waiting else -1
	_page_line = 0
	_answer_text.scroll_to_line(0)
	_answer_text.visible = not waiting and not text.is_empty()


func _show_status(message: String) -> void:
	_status.text = message
	_status.visible = not message.is_empty()
	_speech_box.visible = _answer_text.visible or _status.visible
	_layout()


func _request_speech(turn_token: int) -> void:
	var ipc := get_node_or_null("_MinervaIPC")
	if ipc == null or not ipc.has_method("request_bulk"):
		_report_speech_error("Update Minerva to use her voice.")
		return
	_voice_request += 1
	var generation := _voice_request
	_speech_turn = turn_token
	var result: Dictionary = await ipc.call("request_bulk", SPEECH_CHANNEL, {
		"op": "speak", "text": _answer, "voice": "Ms Water", "backend": "voxcpm2", "style": "neutral",
		"turn_token": turn_token
	}, 10000)
	if generation != _voice_request:
		return
	if not result.get("success", false):
		_report_speech_error(str(result.get("error_message", "Check the voice service.")))


func _report_speech_error(message: String) -> void:
	_finish_speech()
	_show_status("Ms Water couldn’t speak. " + message)


func _on_figure_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if not _waiting_for_voice and _timing == null:
		return
	var turn_token := _speech_turn
	_finish_speech()
	_show_status("")
	_request_voice_stop(turn_token)


func _request_voice_stop(turn_token: int) -> void:
	var ipc := get_node_or_null("_MinervaIPC")
	if ipc != null:
		var reply_id := "secretary-stop:%d" % _voice_request
		request.emit(SPEECH_CHANNEL, {"op": "stop", "turn_token": turn_token}, reply_id)
		await ipc.call("await_reply", reply_id)


func _start_speech(seconds: float, timings: Dictionary) -> void:
	if not _waiting_for_voice or seconds <= 0.0:
		return
	_waiting_for_voice = false
	_line = Lines.verbatim(_answer)
	_timing = Lines.answer_timing(_line, timings, seconds)
	_answer_text.visible_characters = 0
	_answer_text.show()
	_show_status("")
	set_performing(true)


func _animate_speech(heard_seconds: float, paused: bool) -> void:
	if _line == null or _timing == null:
		return
	var count := Lines.typed(_line, _timing, heard_seconds)
	_answer_text.visible_characters = count
	var line := _answer_text.get_character_line(maxi(0, count - 1))
	var page_size := maxi(1, floori(_answer_text.size.y / (_font.get_height(21) + 2.0)))
	if line >= _page_line + page_size:
		_page_line = line
		_answer_text.scroll_to_line(_page_line)
	var shape := "rest" if paused else str(Lines.speaking_mouth(_line, _timing, heard_seconds))
	_character.face.set_mouth_shape(shape)


func _finish_speech() -> void:
	_voice_request += 1
	_speech_turn = -1
	_waiting_for_voice = false
	_line = null
	_timing = null
	_character.face.set_mouth_shape("rest")
	_answer_text.visible_characters = -1
	_answer_text.visible = not _answer.is_empty()
	set_performing(false)


func set_performing(performing: bool) -> void:
	_draw_interval = PERFORMANCE_INTERVAL if performing else IDLE_INTERVAL
	_character.body.idle_preview_interval = 0.0 if performing else IDLE_INTERVAL
	_idle.performing = performing
	if not _suspended and _clock.wait_time != _draw_interval:
		_clock.start(_draw_interval)


func _sync_visibility() -> void:
	if is_visible_in_tree():
		_clock.start(_draw_interval)
		_draw_frame()
	else:
		_clock.stop()
		_suspend()


func _draw_frame() -> void:
	if get_window().mode == Window.MODE_MINIMIZED:
		_suspend()
		if _clock.wait_time != MINIMIZED_POLL_INTERVAL:
			_clock.start(MINIMIZED_POLL_INTERVAL)
		return
	if _suspended:
		_suspended = false
		_stage.process_mode = Node.PROCESS_MODE_INHERIT
	if _clock.wait_time != _draw_interval:
		_clock.start(_draw_interval)
	if not _pointer.visible:
		if Engine.is_in_physics_frame():
			return
		_hold_pointer()
		_pointer.show()
	_update_pointer()
	_update_mouth_anchor()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _suspend() -> void:
	_suspended = true
	_stage.process_mode = Node.PROCESS_MODE_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready():
		_sync_visibility()
