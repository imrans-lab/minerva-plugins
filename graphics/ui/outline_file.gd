extends RefCounted
## Gives the outline of the topics away: as text on the clipboard, or as a file.

const FileQuestion = preload("file_question.gd")
const Notice = preload("notice.gd")
const OutlineFile = preload("outline_file.gd")


static func copy(outline: String, says: Label) -> void:
	if _has_topics(outline, says):
		DisplayServer.clipboard_set(outline)
		says.text = "The outline is copied, %d lines." % outline.split("\n").size()


static func save(panel: Control, outline: String, says: Label, notice: Notice) -> void:
	if _has_topics(outline, says):
		FileQuestion.ask(panel, "*.txt;Text", "outline.txt", func(path: String) -> void: write(path, outline, says, notice))


static func write(path: String, outline: String, says: Label, notice: Notice) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or not file.store_string(outline + "\n"):
		notice.tell("The outline could not be saved to %s." % path)
		return
	says.text = "The outline is saved to %s." % path


static func _has_topics(outline: String, says: Label) -> bool:
	if outline == "":
		says.text = "There are no topics yet, so there is no outline."
	return outline != ""
