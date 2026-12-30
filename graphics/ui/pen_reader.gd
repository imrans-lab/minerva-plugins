extends RefCounted
## The only place that turns input events into pen samples.
##
## The position always comes from the event. Never ask for the mouse position:
## an MPP pen on Windows does not move the mouse pointer, so that works with a
## mouse or a Wacom pen and silently fails with an MPP pen.

const PenReader = preload("pen_reader.gd")
const PenSample = preload("pen_sample.gd")

## After this many movements in a row without a pen reading, it is a mouse.
const MISSING_LIMIT: int = 10

var _missing: int = MISSING_LIMIT
var _pressure: float = 0.0
var _tilt: Vector2 = Vector2.ZERO
var _eraser: bool = false
## Until a pen was there, Godot on Linux says "eraser" or not by chance, also for a mouse.
var _has_seen_pen: bool = false


func is_eraser() -> bool:
	return _eraser


## `to_canvas` maps the event's position to the canvas that is drawn on.
func read(event: InputEventMouse, to_canvas: Transform2D, now_usec: int) -> PenSample:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_missing = _missing + 1 if _has_no_pen_reading(motion) else 0
		if _missing == 0 or _missing > MISSING_LIMIT:
			_pressure = motion.pressure
			_tilt = motion.tilt
		_has_seen_pen = _has_seen_pen or _missing == 0
		_eraser = motion.pen_inverted and _has_seen_pen
	var sample := PenSample.new(to_canvas * event.position, _pressure, _tilt, _eraser, now_usec)
	sample.reported_pressure = motion.pressure if motion != null else -1.0
	sample.unit = to_canvas.get_scale().x
	return sample


## Godot on Linux (X11) forgets the pen's pressure and tilt at every frame. A movement
## that arrives before the next reading looks like a mouse: no tilt, and full pressure
## while touching. Drawn as it is, that makes a blob, so the last reading is kept.
func _has_no_pen_reading(motion: InputEventMouseMotion) -> bool:
	return motion.tilt == Vector2.ZERO and (motion.pressure == 0.0 or motion.pressure == 1.0)
