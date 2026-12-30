extends Node
## Asks the picture generator for one picture at a time. A small program of its own talks
## to the service and logs in, so that this one never sees the login.
##
## Each request has a folder with its words, its pictures and the answer, and it stays:
## an answer was paid for, whatever happens to the board meanwhile.

const PictureMaker = preload("picture_maker.gd")

signal finished(picture: Image, folder: String)
signal failed(why: String)

const FOLDER: String = "user://pictures"

## Seed, steps and so on for the next request; see `PictureSettings`.
var settings: Dictionary = {}

## The program; it gets the folder, the width and the height.
var command: PackedStringArray = [ProjectSettings.globalize_path("res://tools/make-picture/make-picture")]

var _process_id: int = -1
var _folder: String = ""
var _started_ms: int = 0


func is_busy() -> bool:
	return _process_id >= 0


func seconds() -> int:
	return int((Time.get_ticks_msec() - _started_ms) / 1000.0)


## What the service said last about the picture, in plain words.
func stage() -> String:
	var said := ""
	for line: String in FileAccess.get_file_as_string(_folder.path_join("log.txt")).split("\n"):
		if line.begins_with("STAGE ") or line.begins_with("REQUEST SENT"):
			said = line
	if said == "":
		return "Signing in"
	if "ComfyUI" in said:
		return "Job %s, on the graphics card" % said.get_slice(" ", 1).left(8)
	return "Sent, waiting for an answer" if said.begins_with("REQUEST") else "The service has job %s" % said.get_slice(" ", 1).left(8)


## How many pictures may still be made, or -1 for no limit, or when that cannot be found out.
func left() -> int:
	var said: Array = []
	if OS.execute(command[0], command.slice(1) + PackedStringArray(["--left"]), said) != 0:
		return -1
	return (said[0] as String).to_int()


## With a mask only what is white in it changes, and there is just one picture; with
## "extend" in the settings that one gets larger.
## False, with `failed`, when it could not even start.
func start(words: String, pictures: Array[Image], size: Vector2i, mask: Image = null) -> bool:
	_folder = ProjectSettings.globalize_path(FOLDER).path_join(Time.get_datetime_string_from_system().replace(":", "-")
		+ "-%03d" % (Time.get_ticks_msec() % 1000))
	var error := DirAccess.make_dir_recursive_absolute(_folder)
	var file := FileAccess.open(_folder.path_join("prompt.txt"), FileAccess.WRITE) if error == OK else null
	if file == null or not file.store_string(words):
		failed.emit("the folder %s cannot be written" % _folder)
		return false
	file.close()
	var chosen := FileAccess.open(_folder.path_join("settings.json"), FileAccess.WRITE)
	if chosen == null or not chosen.store_string(JSON.stringify(settings)):
		failed.emit("the folder %s cannot be written" % _folder)
		return false
	chosen.close()
	var files: Dictionary = {}
	if mask != null:
		files = {"image.png": pictures[0], "mask.png": mask}
	elif settings.has("extend"):
		files = {"image.png": pictures[0]}
	else:
		for i: int in pictures.size():
			files["image%d.png" % (i + 1)] = pictures[i]
	for name: String in files:
		if (files[name] as Image).save_png(_folder.path_join(name)) != OK:
			failed.emit("the folder %s cannot be written" % _folder)
			return false
	_started_ms = Time.get_ticks_msec()
	_process_id = OS.create_process(command[0], command.slice(1) + PackedStringArray([_folder, str(size.x), str(size.y)]))
	if _process_id < 0:
		failed.emit("its program did not start")
	return _process_id >= 0


func _process(_delta: float) -> void:
	if _process_id < 0 or OS.is_process_running(_process_id):
		return
	_process_id = -1
	var out := _folder.path_join("out.png")
	var picture := Image.new()
	if FileAccess.file_exists(out) and picture.load(out) == OK:
		finished.emit(picture, _folder)
		return
	var said := FileAccess.get_file_as_string(_folder.path_join("log.txt")).strip_edges().split("\n")
	var why := said[-1].trim_prefix("STAGE ")
	failed.emit(why if why != "" else "no reason was given")
