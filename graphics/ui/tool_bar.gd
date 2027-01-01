extends BoxContainer
## The controls at the top. The first row is always the same, the second has what the tool
## in use needs. Side by side in a wide pane, else one below the other. It depends only
## on the width of the pane, so nothing jumps when one takes another tool.

const ToolRow = preload("tool_row.gd")

## From this width on both rows are side by side.
const ONE_LINE: float = 1100.0
## Below this the tool button shows only its icon.
const NAMES_TOOL: float = 420.0

@onready var _tools: ToolRow = %Tools
@onready var _options: ToolRow = %Options


func fit(width: float) -> void:
	vertical = width < ONE_LINE
	%ToolMenu.is_short = width < NAMES_TOOL
	# Layers stays at the right end, above the list it opens.
	var last := _tools if vertical else _options
	if last.pinned == null:
		var layers: Control = %ShowLayers
		_tools.pinned = null
		_options.pinned = null
		if layers.get_parent() != last:
			layers.reparent(last, false)
			layers.owner = owner
		last.pinned = layers
	_tools.custom_minimum_size.x = 0.0 if vertical else _tools.natural_width()


## Puts the opened rests of the rows away.
func close() -> void:
	_tools.is_open = false
	_options.is_open = false


func is_open() -> bool:
	return _tools.is_open or _options.is_open
