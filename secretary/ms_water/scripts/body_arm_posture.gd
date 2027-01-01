extends Resource
## A relaxed arm pose expressed in the same dials as BodyArm.

@export var raise: float
@export var forward: float
@export var bend: float
@export var twist: float


func _init(p_raise: float = 0.0, p_forward: float = 0.0, p_bend: float = 0.0, p_twist: float = 0.0) -> void:
	raise = p_raise
	forward = p_forward
	bend = p_bend
	twist = p_twist
