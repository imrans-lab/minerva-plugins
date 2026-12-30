extends PanelContainer
## Says why something was not done, and stays until one closes it. It can be copied and
## is in Minerva's log, so that one can also look it up afterwards.

const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")

@onready var _says: Label = %NoticeSays
@onready var _help: Button = %NoticeHelp

var text: String:
	get:
		return _says.text if visible else ""
var _act: Callable = Callable()


func _ready() -> void:
	%NoticeCopy.pressed.connect(func() -> void: DisplayServer.clipboard_set(_says.text))
	%NoticeClose.pressed.connect(hide)
	_help.pressed.connect(func() -> void:
		hide()
		_act.call())


## With `help` there is a button of that name, which does `act`.
func tell(why: String, help: String = "", act: Callable = Callable()) -> void:
	_says.text = why
	_help.text = help
	_help.visible = help != ""
	_act = act
	visible = true
	push_error("Graphics: " + why)


## An extended part has a hole where the picture is that it was made from.
func tell_of_hole(board: PenBoard, part: Rect2) -> void:
	var hidden := board.hidden_pictures(part)
	if hidden.is_empty():
		tell("Nothing was sent: this has a hole, or see-through places. If you deleted the layer it was extended from, Undo brings that back. Next time, tap Flatten visible before you delete such layers.")
		return
	var titles := ", ".join(hidden.map(func(layer: PenLayer) -> String: return layer.title))
	tell("Nothing was sent: this has a hole, because something is hidden (%s). Show it, then extend again." % titles, "Show", func() -> void:
		for layer: PenLayer in hidden:
			if is_instance_valid(layer):
				layer.visible = true
		board.layers_changed.emit()
		board.changed.emit())
