extends Node
## Asks the picture generator for one picture at a time, through the program of this
## plugin. That gets the login from Minerva, so that the panel never sees it.
##
## Each request has a folder for its pictures and the answer. A picture whose tab was
## closed meanwhile was paid for too: it is moved to the kept pictures.

const PictureMaker = preload("picture_maker.gd")

signal finished(picture: Image, folder: String)
signal failed(why: String)

const CHANNEL: String = "minerva_graphics_generate_picture_file"
const DATA: String = "user://plugins/data/graphics"
const TIMEOUT_MS: int = 380000
## Then nothing was made, and the folder is of no use. After any other error it stays.
const REFUSALS: Array[String] = ["invalid_request", "invalid_job", "invalid_image", "image_too_large", "input_cleanup_failed",
	"busy", "account_unavailable", "account_timeout", "connection_failed", "service_refused", "generation_timeout",
	"generation_failed", "no_picture", "plugin_not_running"]

## The requests of all tabs.
static var _under_way: Dictionary = {}

## Seed, steps and so on for the next request, see `PictureSettings`; or "extend" with the
## pixels to add on each side.
var settings: Dictionary = {}
## Gets the channel, what to send and the longest wait, and returns the answer.
var ask: Callable = Callable()

var _folder: String = ""
var _is_busy: bool = false
var _started_ms: int = 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_under_way.erase(_folder)


func is_busy() -> bool:
	return _is_busy


func seconds() -> int:
	return int((Time.get_ticks_msec() - _started_ms) / 1000.0)


## What the service said last about the picture, in plain words.
func stage() -> String:
	var path := _folder.path_join("stage.txt")
	var said := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	if said == "":
		return "Signing in"
	var job := said.get_slice(" ", 0).left(8)
	if job == "sent":
		return "Sent, waiting for an answer"
	return "Job %s, on the graphics card" % job if "ComfyUI" in said else "The service has job %s" % job


## With a mask only what is white in it changes, and there is just one picture; with
## "extend" in the settings that one gets larger.
## False, with `failed`, when it could not even start.
func start(words: String, pictures: Array[Image], size: Vector2i, mask: Image = null) -> bool:
	var data := ProjectSettings.globalize_path(DATA)
	var id := "%d-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec(), randi()]
	_folder = data.path_join("picture-requests").path_join(id)
	var order := _order(words, pictures.size(), size, mask != null)
	var files: Array[Dictionary] = []
	var is_written := DirAccess.make_dir_recursive_absolute(_folder) == OK
	var inputs := pictures.duplicate()
	if mask != null:
		inputs.append(mask)
	for i: int in inputs.size():
		var name := "input-%d.png" % i
		is_written = is_written and (inputs[i] as Image).save_png(_folder.path_join(name)) == OK
		files.append({"file": name, "role": order.roles[i], "filename": "%s.png" % order.roles[i]})
	if not is_written:
		clear(_folder)
		failed.emit("the folder %s cannot be written" % _folder)
		return false
	_started_ms = Time.get_ticks_msec()
	_is_busy = true
	_under_way[_folder] = true
	_wait_for({"job": id, "data_directory": data, "topic": "media_gen/" + order.workflow, "workflow": order.workflow,
		"parameters": order.parameters, "files": files})
	return true


func _wait_for(what: Dictionary) -> void:
	var folder := _folder
	var answer: Dictionary = await ask.call(CHANNEL, what, TIMEOUT_MS)
	_under_way.erase(folder)
	_is_busy = false
	var result := folder.path_join("result.png")
	if not answer.get("success", false):
		var why := str(answer.get("error_message", "the program of the plugin did not answer"))
		if FileAccess.file_exists(result) or FileAccess.file_exists(folder.path_join("result.partial")):
			why += " What came is in %s" % folder
		elif answer.get("error_code", "") in REFUSALS or answer.get("error_code", "") == "output_unavailable":
			clear(folder)
		else:
			why += " It may have been made and charged for."
		failed.emit(why)
		return
	var picture := Image.new()
	if not FileAccess.file_exists(result) or picture.load(result) != OK:
		failed.emit("what came back cannot be read; it is in %s" % folder)
		return
	finished.emit(picture, folder)


## The workflow, its parameters, and what each picture is for.
func _order(words: String, count: int, size: Vector2i, has_mask: bool) -> Dictionary:
	if settings.has("extend"):
		var sides: Dictionary = settings.extend.duplicate()
		sides["positive_prompt"] = words
		return {"workflow": "image_outpainting", "parameters": sides, "roles": ["image"]}
	var parameters: Dictionary = {"positive_prompt": words, "negative_prompt": "", "width": size.x, "height": size.y,
		"steps": 8, "cfg": 1.0, "denoise": 1.0}
	var workflow: String = settings.get("workflow", "qwen_2511_flex")
	var roles: Array = ["image1", "image2", "image3"]
	# The older Qwen makes and edits with two workflows, and calls its picture "image".
	if has_mask:
		workflow = "image_selective_editing"
		roles = ["image", "mask"]
		parameters["mask_channel"] = "red"
	elif workflow == "image_generation" and count == 1:
		workflow = "image_editing"
		roles = ["image"]
	elif count > 0 or workflow not in ["z_turbo_image_generate", "image_generation"]:
		workflow = "qwen_2511_flex"
		parameters["steps"] = 4
		parameters["use_empty_latent"] = true
		for i: int in 3:
			parameters["use_empty_image%d" % (i + 1)] = count <= i
	for name: String in ["seed", "steps", "cfg", "negative_prompt"]:
		if settings.has(name):
			parameters[name] = settings[name]
	if count == 1 and not has_mask:
		for name: String in ["denoise", "use_empty_latent"]:
			if settings.has(name) and parameters.has(name):
				parameters[name] = settings[name]
	return {"workflow": workflow, "parameters": parameters, "roles": roles}


## Takes away the folder of a request, but nothing in it that is not from here.
static func clear(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for name: String in ["input-0.png", "input-1.png", "input-2.png", "input-3.png", "result.png", "result.partial", "stage.txt"]:
		if FileAccess.file_exists(folder.path_join(name)):
			DirAccess.remove_absolute(folder.path_join(name))
	if DirAccess.get_files_at(folder).is_empty() and DirAccess.get_directories_at(folder).is_empty():
		DirAccess.remove_absolute(folder)


## Moves the finished pictures nobody waits for to a folder, and returns that, or "".
static func keep_unclaimed() -> String:
	var data := ProjectSettings.globalize_path(DATA)
	var kept := data.path_join("kept-pictures")
	var any := false
	for id: String in DirAccess.get_directories_at(data.path_join("picture-requests")) if DirAccess.dir_exists_absolute(data.path_join("picture-requests")) else PackedStringArray():
		var folder := data.path_join("picture-requests").path_join(id)
		if _under_way.has(folder) or not FileAccess.file_exists(folder.path_join("result.png")):
			continue
		if DirAccess.make_dir_recursive_absolute(kept) == OK and DirAccess.rename_absolute(folder.path_join("result.png"), kept.path_join(id + ".png")) == OK:
			clear(folder)
			any = true
	return kept if any else ""
