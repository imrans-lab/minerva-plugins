extends Button
## One button for several tools, as in the graphics editor v2, because a pane is
## often narrow. It shows the tool last used. A tap goes back to that tool; when it
## is already in use, the tap opens the list.

const ToolMenu = preload("tool_menu.gd")

## Only the icon, for a narrow pane.
var is_short: bool = false:
	set(value):
		is_short = value
		_show_tool()

var _list: PopupPanel = null
var _tool: Button = null


func use(list: PopupPanel) -> void:
	_list = list
	for tool: Button in list.find_children("*", "Button"):
		tool.pressed.connect(list.hide)
		if tool.button_pressed:
			_tool = tool
	_tool.button_group.pressed.connect(_on_tool_pressed)
	pressed.connect(_on_pressed)
	_on_tool_pressed(_tool)


func _on_tool_pressed(tool: BaseButton) -> void:
	if _list.is_ancestor_of(tool):
		_tool = tool as Button
	_show_tool()
	set_pressed_no_signal(_tool.button_pressed)


func _show_tool() -> void:
	if _tool == null:
		return
	text = "" if is_short else _tool.text
	icon = _tool.icon
	custom_minimum_size.x = 48.0 if is_short else 120.0


## Back to the tool last chosen here.
func go_back() -> void:
	_tool.button_pressed = true


func _on_pressed() -> void:
	if _tool.button_pressed:
		_list.popup(Rect2i(Vector2i(get_screen_position() + Vector2(0.0, size.y)), Vector2i.ZERO))
	_tool.button_pressed = true
	set_pressed_no_signal(true)
