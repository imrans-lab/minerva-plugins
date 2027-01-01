extends ImageTexture
## An icon of this plugin. Installed plugins have no imported pictures, so it is read
## from its file.

@export var file: String:
	set(value):
		file = value
		var folder: String = (get_script() as Script).resource_path.get_base_dir()
		var image := Image.load_from_file(ProjectSettings.globalize_path(folder.path_join("icons/" + value)))
		if image != null:
			set_image(image)


static func of(name: String) -> ImageTexture:
	var icon := new()
	icon.file = name
	return icon
