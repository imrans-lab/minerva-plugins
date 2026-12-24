extends RefCounted

class DrawStrokeCommand extends RefCounted:
	var before_image: Image
	var after_image: Image
	var _layer: Control

	func _init(target_layer: Control) -> void:
		_layer = target_layer
		before_image = _layer.image.duplicate()

	func finalize_stroke() -> void:
		after_image = _layer.image.duplicate()

	func undo() -> void:
		_layer.image = before_image.duplicate()

	func redo() -> void:
		_layer.image = after_image.duplicate()
