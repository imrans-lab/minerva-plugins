extends RefCounted
## Asks for a file to open or to save, with the window of the system.


static func ask(panel: Control, kinds: String, file_name: String, then: Callable, mode: FileDialog.FileMode = FileDialog.FILE_MODE_SAVE_FILE) -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = [kinds]
	dialog.current_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	dialog.current_file = file_name
	panel.add_child(dialog)
	dialog.file_selected.connect(func(path: String) -> void:
		then.call(path)
		dialog.queue_free())
	dialog.files_selected.connect(func(paths: PackedStringArray) -> void:
		then.call(paths)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered_ratio(0.6)
