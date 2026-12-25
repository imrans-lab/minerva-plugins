extends ImageTexture

@export var file: String:
	set(value):
		file = value
		var dir: String = (get_script() as Script).resource_path.get_base_dir()
		var image := Image.load_from_file(ProjectSettings.globalize_path(dir.path_join("icons/" + value)))
		if image != null:
			set_image(image)
