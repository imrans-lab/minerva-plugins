extends MenuButton
## The words of earlier pictures, the newest first, to use or change them again.

const PromptHistory = preload("prompt_history.gd")

signal picked(words: String)

const PATH: String = "user://prompts.json"
const MOST: int = 30
const SHOWN: int = 60

var _all: Array[String] = []


func _ready() -> void:
	var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
	if read is Array:
		_all.assign(read.filter(func(one: Variant) -> bool: return one is String))
	get_popup().add_theme_constant_override("v_separation", 14) # Room for a pen.
	get_popup().id_pressed.connect(func(id: int) -> void: picked.emit(_all[id]))
	_show()


func remember(words: String) -> void:
	words = words.strip_edges()
	if words == "":
		return
	_all.erase(words)
	_all.push_front(words)
	_all.resize(mini(_all.size(), MOST))
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify(_all)):
		push_error("The words could not be kept in %s." % PATH)
	_show()


func _show() -> void:
	disabled = _all.is_empty()
	get_popup().clear()
	for i: int in _all.size():
		var line := _all[i].replace("\n", " ")
		get_popup().add_item(line if line.length() <= SHOWN else line.left(SHOWN - 1) + "…", i)
