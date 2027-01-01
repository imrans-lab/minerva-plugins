extends RefCounted
## One reading of the pen. Tools get these and never see an input event.

const PenSample = preload("pen_sample.gd")

var position: Vector2
var pressure: float
## What Godot said, before the reader repaired it; -1 for a press or release.
var reported_pressure: float = -1.0
var tilt: Vector2
var eraser: bool
var time_usec: int
## Board units per screen pixel when it was drawn. So the pen is equally thick on
## the screen at every zoom.
var unit: float = 1.0


func _init(at: Vector2, how_hard: float, lean: Vector2, eraser_end: bool, when_usec: int) -> void:
	position = at
	pressure = how_hard
	tilt = lean
	eraser = eraser_end
	time_usec = when_usec


## The sample a pen would have given part of the way to the next one.
func between(next: PenSample, share: float) -> PenSample:
	var sample := PenSample.new(position.lerp(next.position, share), lerpf(pressure, next.pressure, share),
		tilt.lerp(next.tilt, share), eraser, int(lerpf(time_usec, next.time_usec, share)))
	sample.unit = lerpf(unit, next.unit, share)
	return sample
