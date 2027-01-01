extends SceneTree
## Run on a display with SECRETARY_W2_PANEL_DIR set to the packaged ms_water directory.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var problem := await _draw_panel()
	if problem.is_empty():
		print("PASS: Ms Water draws from the packaged panel files alone.")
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
	var viewport := panel.get_node_or_null("Viewport") as SubViewport
	var frame := panel.get_node_or_null("Frame/Square/Image") as TextureRect
	if viewport == null or frame == null or frame.texture != viewport.get_texture():
		return "The panel did not attach its canvas to its viewport."
	await create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != Vector2i(320, 480):
		return "The figure's viewport did not render at its packaged size."
	var colors := {}
	for x in range(80, 240, 8):
		for y in range(48, 432, 8):
			var pixel := image.get_pixel(x, y)
			if pixel.a > 0.5:
				colors[pixel.to_rgba32()] = true
	return "The canvas did not draw the figure." if colors.size() < 20 else ""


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
