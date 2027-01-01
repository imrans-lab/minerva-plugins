extends SceneTree
## Run on a display with SECRETARY_W2_PANEL_DIR set to the packaged ms_water directory.


class SpeechIPC extends Node:
	var spoken := ""
	var speech_turn: int = -1

	func request_bulk(_channel: String, payload: Dictionary, _timeout: int) -> Dictionary:
		spoken = str(payload.get("text", ""))
		speech_turn = payload.get("turn_token", -1)
		return {"success": true}

	func await_reply(_reply_id: String) -> Dictionary:
		return {"success": true}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var problem := await _draw_panel()
	if problem.is_empty():
		print("PASS: The packaged Ms Water panel draws, holds the pointer and keeps both bubbles readable.")
		print("=== Results: 1 passed, 0 failed ===")
		quit()
	else:
		printerr("FAIL: ", problem)
		print("=== Results: 0 passed, 1 failed ===")
		quit(1)


func _draw_panel() -> String:
	var source := OS.get_environment("SECRETARY_W2_PANEL_DIR")
	if not source.is_absolute_path() or DisplayServer.get_name() == "headless":
		return "Set SECRETARY_W2_PANEL_DIR to the packaged panel directory and run with a display."
	var directory := OS.get_user_data_dir().path_join("ms-water-panel-test")
	if DirAccess.dir_exists_absolute(directory):
		return "Use a fresh test profile."
	if not _copy_panel_files(source, directory):
		return "Could not copy the packaged panel directory."
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(source.get_base_dir().path_join("manifest.json")))
	if not manifest is Dictionary:
		return "The packaged Secretary manifest could not be read."
	var declared := false
	var prefix := source.get_file() + "/"
	for entry: Dictionary in manifest.get("ui", {}).get("panels", []):
		if entry.get("name") != "ms_water":
			continue
		declared = true
		for script: String in entry.get("scripts", []):
			if not script.begins_with(prefix) or not FileAccess.file_exists(directory.path_join(script.trim_prefix(prefix))):
				return "The panel is missing its declared script " + script
	if not declared:
		return "The manifest does not declare the Ms Water panel."
	var scene := load(directory.path_join("Panel.tscn")) as PackedScene
	if scene == null:
		return "The standalone panel scene could not load."
	var panel := scene.instantiate() as Control
	root.add_child(panel)
	panel.size = Vector2(320, 660)
	var viewport := panel.get_node_or_null("Viewport") as SubViewport
	var frame := panel.get_node_or_null("Frame/Square/Image") as TextureRect
	if viewport == null or frame == null or frame.texture != viewport.get_texture():
		return "The panel did not attach its canvas to its viewport."
	await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != viewport.size:
		return "The figure's viewport did not render."
	var expected_height := roundi(minf(frame.size.y, frame.size.x * 1.5))
	if absi(viewport.size.y - expected_height) > 1 or absi(viewport.size.x - roundi(expected_height / 1.5)) > 1:
		return "The figure must render at its display size and original proportions."
	var colors := {}
	for x: int in range(floori(viewport.size.x * 0.25), floori(viewport.size.x * 0.75), 8):
		for y: int in range(floori(viewport.size.y * 0.1), floori(viewport.size.y * 0.9), 8):
			var pixel := image.get_pixel(x, y)
			if pixel.a > 0.5:
				colors[pixel.to_rgba32()] = true
	if colors.size() < 20:
		return "The canvas did not draw the figure."
	var character: Node3D = panel.get_node("Viewport/Stage/MsWater")
	var pointer: Node3D = panel.get_node("Viewport/Stage/Pointer")
	if not pointer.visible or not _has_both_grips(character, pointer):
		return "Both paws need to close around the visible wooden pointer at rest."
	var answer := "The seedlings are ready. ".repeat(50)
	panel.call("on_left_chat", {"kind": "restore", "question": "How is the tour looking?", "answer": answer})
	var reply: Control = panel.get_node("ReplyBubble")
	var question: Control = panel.get_node("QuestionBubble")
	var reply_text := reply.get_child(0).get_child(0) as RichTextLabel
	var question_text := question.get_child(0) as RichTextLabel
	var status := reply.get_child(0).get_child(1) as Label
	for area: Vector2 in [Vector2(310, 700), Vector2(985, 1190), Vector2(650, 255), Vector2(380, 1260)]:
		panel.size = area
		await process_frame
		var bounds := Rect2(Vector2.ZERO, area)
		if not bounds.encloses(reply.get_rect()) or not bounds.encloses(question.get_rect()) \
				or reply.get_rect().intersects(question.get_rect()) or reply.get_rect().intersects(panel.get_node("Frame").get_rect()):
			return "The bubbles must fit within the panel and clear the figure and each other."
	if reply_text.text != answer or question_text.text != "You said:\nHow is the tour looking?":
		return "The bubbles did not keep the whole answer and the latest user words."
	if not reply_text.scroll_active:
		return "An answer taller than the available area must scroll."
	var figure := panel.get_node("Frame") as Control
	var figure_rect := figure.get_rect()
	panel.call("on_left_chat", {"kind": "restore", "question": "How is the tour looking?",
		"answer": "The seedlings are ready. Start the tour by the south window."})
	await process_frame
	if reply_text.scroll_active or reply_text.get_content_height() > reply_text.size.y \
			or figure.get_rect() != figure_rect or reply.get_rect().end.y > figure.position.y:
		return "A short answer must fit above the unchanged figure without scrolling."
	var ipc := SpeechIPC.new()
	ipc.name = "_MinervaIPC"
	panel.add_child(ipc)
	panel.call("on_left_chat", {"kind": "started", "question": "One more question"})
	if reply_text.visible or not reply_text.text.is_empty() or question_text.text != "You said:\nOne more question":
		return "A new question must clear the previous answer."
	panel.call("on_left_chat", {"kind": "finished", "answer": "An incomplete reply.", "error": "The model failed."})
	if reply_text.visible or status.text != "The model failed.":
		return "A failed turn should show its error alone."
	var thinking_height := reply.size.y
	panel.call("on_left_chat", {"kind": "finished", "answer": answer, "outcome": "ok", "turn_token": 42})
	if reply_text.visible or status.text != "Thinking…" or reply.size.y > thinking_height * 1.25:
		return "Voice preparation must keep the small Thinking bubble."
	panel.call("on_left_chat", {"kind": "speech_ended", "cancelled": true})
	if not reply_text.visible or reply_text.visible_characters != -1 or reply_text.text != answer or status.visible:
		return "Stopping during synthesis must show the whole answer."
	panel.call("on_left_chat", {"kind": "finished", "answer": answer, "outcome": "ok", "turn_token": 42})
	var words: Array[Dictionary] = []
	for index: int in answer.strip_edges().split(" ").size():
		words.append({"s": index * 800, "e": (index + 1) * 800})
	panel.call("on_left_chat", {"kind": "speech_started", "seconds": words.size() * 0.8,
		"timings": {"cues": [{"words": words}]}})
	panel.call("on_left_chat", {"kind": "speech_position", "seconds": 0.1, "paused": false})
	if not reply_text.visible or status.visible or reply_text.visible_characters != 1 or not _has_both_grips(character, pointer):
		return "Playback must reveal the active word letter by letter and keep both paws on the pointer."
	panel.call("on_left_chat", {"kind": "speech_position", "seconds": 0.1, "paused": true})
	if reply_text.visible_characters != 1 or character.face.mouth != 0:
		return "A paused sound must hold the displayed letters and rest her mouth."
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	panel.call("_on_figure_input", click)
	if reply_text.visible_characters != -1 or reply_text.text != answer or character.face.mouth != 0:
		return "Clicking Ms Water must stop the performance and leave the entire answer readable."
	panel.call("on_left_chat", {"kind": "finished", "answer": answer, "outcome": "ok", "turn_token": 42})
	panel.call("_on_figure_input", click)
	if not reply_text.visible or reply_text.visible_characters != -1 or status.visible:
		return "Clicking during synthesis must show the whole answer."
	var code := char(96) + "label_2 **as written**" + char(96)
	var literal_lines := "\n- - -\n" + char(96).repeat(3) + "\n# **literal**\n" + char(96).repeat(3)
	var markdown := "\n".join(["## The tour ##", "- **Bring** *water* and " + code + ".",
		"1. Read the [plant notes](https://example.com/plants).",
		"2) Bring the key.",
		"Choose **A** or **B**. Choose *A* or *B*."]) + literal_lines
	var plain := "The tour\nBring water and label_2 **as written**.\n1. Read the plant notes.\n2) Bring the key.\nChoose A or B. Choose A or B." + literal_lines
	panel.call("on_left_chat", {"kind": "finished", "answer": markdown, "outcome": "ok", "turn_token": 42})
	if reply_text.text != plain or ipc.spoken != plain or ipc.speech_turn != 42:
		return "Speech must carry its originating turn and use the same readable text as the answer bubble."
	panel.call("on_left_chat", {"kind": "restore", "question": "The tour", "answer": markdown})
	if reply_text.text != plain:
		return "A restored answer must use the same readable text."
	return ""


func _has_both_grips(character: Node3D, pointer: Node3D) -> bool:
	var body: Node = character.get("body")
	var arms: Array = body.limbs.arms
	for index: int in arms.size():
		var distance := 0.3 if index == 0 else 1.3
		var arm: Variant = arms[index]
		var grip: Vector3 = body.skeleton.to_global(arm.moved_hand() * arm.rod_in_hand * Vector3(distance, 0.0, 0.0))
		var wood := pointer.to_global(Vector3(distance / 1.25, 0.0, 0.0))
		if grip.distance_to(wood) > 0.08 or arm.grip != 1.0:
			return false
	return arms.size() == 2


func _copy_panel_files(source: String, destination: String) -> bool:
	var input := DirAccess.open(source)
	if input == null or DirAccess.make_dir_recursive_absolute(destination) != OK:
		return false
	for name in input.get_files():
		if DirAccess.copy_absolute(source.path_join(name), destination.path_join(name)) != OK:
			return false
	for name in input.get_directories():
		if not _copy_panel_files(source.path_join(name), destination.path_join(name)):
			return false
	return true
