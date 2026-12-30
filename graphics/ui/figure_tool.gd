extends RefCounted
## Draws a shape or an arrow by dragging. An arrow holds what it starts or ends on,
## which is outlined before and while drawing.

const ArrowRoute = preload("arrow_route.gd")
const BoardArrow = preload("board_arrow.gd")
const BoardBubble = preload("board_bubble.gd")
const BoardFigure = preload("board_figure.gd")
const BoardItem = preload("board_item.gd")
const BoardShape = preload("board_shape.gd")
const FigureTool = preload("figure_tool.gd")
const LayerOutline = preload("layer_outline.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const SpotMarks = preload("spot_marks.gd")

signal drawn(figure: BoardFigure)

const REACH: float = 8.0
## An arrow takes a connection point this near.
const SPOT_REACH: float = 16.0
const DRAG_STARTS: float = 6.0

## Set by the bar for the next figure.
var color: Color = Color.WHITE
var thickness: float = BoardFigure.USUAL_THICKNESS
var filled: bool = false
## See-through black for the usual one, the colour of the line.
var fill: Color = Color.TRANSPARENT
## The next shape is a speech bubble.
var is_bubble: bool = false
var heads: BoardArrow.Heads = BoardArrow.Heads.END
var route: ArrowRoute.Kind = ArrowRoute.Kind.CORNERS

var _board: PenBoard = null
var _hover: LayerOutline = null
var _marks: SpotMarks = null
var _figure: BoardFigure = null
var _from: Vector2 = Vector2.ZERO


func _init(board: PenBoard, hover: LayerOutline, marks: SpotMarks) -> void:
	_board = board
	_hover = hover
	_marks = marks


func is_busy() -> bool:
	return _figure != null


## `form` is a BoardShape.Form, or -1 for an arrow.
func use(form: int, mouse: InputEventMouse, button: InputEventMouseButton) -> void:
	var to_screen := _board.active.get_global_transform_with_canvas()
	var here := to_screen.affine_inverse() * mouse.position
	var unit := 1.0 / to_screen.get_scale().x
	var is_left := button != null and button.button_index == MOUSE_BUTTON_LEFT
	var target: BoardItem = null
	var spot := BoardItem.NOWHERE
	if form < 0:
		target = _board.attachable_at(here + _board.active.position, REACH * unit)
		_hover.visible = target != null
		_marks.visible = target != null
		if target != null:
			_hover.show_item(target, "")
			var on_layer := here + _board.active.position - (target.get_parent() as PenLayer).position
			spot = target.spot_at(on_layer, SPOT_REACH * unit)
			_marks.show_for(target, spot)
	if _figure == null:
		if is_left and button.pressed:
			_start(form, here, unit, target, spot)
		return
	if form < 0:
		var arrow := _figure as BoardArrow
		arrow.ends[1] = here
		if mouse.shift_pressed and target == null:
			var way := here - arrow.ends[0]
			arrow.ends[1] = arrow.ends[0] + Vector2.from_angle(snappedf(way.angle(), PI / 4.0)) * way.length()
		arrow.held[1] = target.id if target != null and target.id != arrow.held[0] else 0
		arrow.spots_held[1] = spot
		_board.follow()
	elif _figure is BoardBubble:
		_place_bubble(_figure as BoardBubble, here, here.distance_to(_from) > DRAG_STARTS * unit)
	else:
		var way := here - _from
		if mouse.shift_pressed:
			# As wide as high.
			way = Vector2(-1.0 if way.x < 0.0 else 1.0, -1.0 if way.y < 0.0 else 1.0) * maxf(absf(way.x), absf(way.y))
		(_figure as BoardShape).box = Rect2(_from, Vector2.ZERO).expand(_from + way)
	if is_left and not button.pressed:
		_finish(_figure is BoardBubble or here.distance_to(_from) > DRAG_STARTS * unit)


## One presses on who speaks and drags to where the words go. After a tap the words go
## there, and the tail points down.
func _place_bubble(bubble: BoardBubble, here: Vector2, is_dragged: bool) -> void:
	bubble.box = Rect2(here - bubble.smallest() * 0.5, bubble.smallest())
	bubble.tip = _from if is_dragged else here + bubble.smallest() * Vector2(-0.25, 1.15)
	var way := bubble.tip - here
	# Bent a little, so that it comes out of the bubble more steeply.
	bubble.bend = Vector2(0.0, -0.1 * signf(way.x * way.y))


func _start(form: int, here: Vector2, unit: float, target: BoardItem, spot: Vector2) -> void:
	_board.begin_action()
	_from = here
	if form < 0:
		var arrow := BoardArrow.new()
		arrow.heads = heads
		arrow.route = route
		arrow.spots_held[0] = spot
		arrow.ends = [here, here]
		arrow.held[0] = target.id if target != null else 0
		_figure = arrow
	else:
		var shape := BoardBubble.new() if is_bubble else BoardShape.new()
		shape.form = form
		shape.filled = filled or is_bubble
		shape.fill = Color.WHITE if is_bubble else fill
		shape.box = Rect2(here, Vector2.ZERO)
		_figure = shape
	_figure.color = color
	_figure.thickness = thickness
	_figure.unit = unit
	if is_bubble:
		_figure.color = Color.BLACK
		(_figure as BoardBubble).has_tail = form != BoardShape.Form.BOX
		_place_bubble(_figure as BoardBubble, here, false)
	_board.active.add_child(_figure)


func _finish(is_large_enough: bool) -> void:
	var figure := _figure
	_figure = null
	_hover.visible = false
	_marks.visible = false
	if not is_large_enough:
		figure.free()
	_board.end_action()
	if is_large_enough:
		drawn.emit(figure)
