extends Node2D
## Shows how much the eraser takes away.

const EraserRing = preload("eraser_ring.gd")

var _radius: float = 0.0


func show_at(where: Vector2, radius: float) -> void:
	position = where
	_radius = radius
	visible = true
	queue_redraw()


func _draw() -> void:
	draw_arc(Vector2.ZERO, _radius, 0.0, TAU, 48, Color.INDIAN_RED, 1.5, true)
