extends Camera2D
## Where we are on the endless board: moving, zooming and the dot grid behind it.

const BoardView = preload("board_view.gd")

const MIN_ZOOM: float = 0.01
const MAX_ZOOM: float = 8.0
## Dots on the screen are never closer than this; further out, the grid gets coarser.
const CLOSEST_DOTS: float = 24.0
const GRID: float = 32.0

@onready var _grid: ColorRect = %Grid


func _ready() -> void:
	_grid.resized.connect(_update_grid)
	_update_grid()


func pan(on_screen: Vector2) -> void:
	position -= on_screen / zoom.x
	_update_grid()


## Zooms so that what is under `at` stays under it.
func zoom_at(at: Vector2, factor: float) -> void:
	var to := clampf(zoom.x * factor, MIN_ZOOM, MAX_ZOOM)
	var from_middle := at - _grid.size * 0.5
	position += from_middle / zoom.x - from_middle / to
	zoom = Vector2.ONE * to
	_update_grid()


func show_place(at: Vector2, how_large: float) -> void:
	position = at
	zoom = Vector2.ONE * clampf(how_large, MIN_ZOOM, MAX_ZOOM)
	_update_grid()


func show_area(area: Rect2) -> void:
	if not area.has_area():
		return
	var fitting := _grid.size * 0.9 / area.size
	zoom = Vector2.ONE * clampf(minf(fitting.x, fitting.y), MIN_ZOOM, 1.0)
	position = area.get_center()
	_update_grid()


func _update_grid() -> void:
	var spacing := GRID * zoom.x
	while spacing < CLOSEST_DOTS:
		spacing *= 4.0
	while spacing > CLOSEST_DOTS * 4.0:
		spacing /= 4.0
	var start := _grid.size * 0.5 - position * zoom.x
	var shader := _grid.material as ShaderMaterial
	shader.set_shader_parameter("spacing", spacing)
	shader.set_shader_parameter("start", start.posmod(spacing))
