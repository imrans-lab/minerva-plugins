extends Node
## Moves Ms Water's whiskers the way a cat's move.
##
## Each side's whiskers are one part on a pivot at the whisker pad. They sweep forward (curious,
## alert, about to pounce) or back along her cheeks (scared, angry), fan out or bunch together, and
## droop. A whisker pose is Vector3(sweep, spread, droop), each from -1 or 0 to 1. The whiskers'
## shader does the moving, so that whiskers swept back bend round her cheek and lie on her fur.

const POSES: Dictionary[StringName, Vector3] = {
	&"neutral": Vector3.ZERO,
	&"forward": Vector3(1.0, 0.7, 0.0),
	&"back": Vector3(-1.0, -0.8, 0.1),
	&"droop": Vector3(-0.2, -0.4, 1.0),
}
## How far the whiskers swing about the upright for a sweep of 1 (forward) and -1 (back), in degrees.
const SWEEP_FORWARD_DEGREES: float = 30.0
const SWEEP_BACK_DEGREES: float = 34.0
## How much taller the fan gets at a spread of 1 and flatter at -1, as a fraction of its drawn height.
const SPREAD: float = 0.4
## How far the tips sink for a droop of 1, in degrees.
const DROOP_DEGREES: float = 16.0
## How far a twitch flicks them from wherever they are.
const TWITCH: Vector3 = Vector3(0.45, 0.35, 0.0)

## How far a posed whisker can be from where it is built; the renderer has to be told, or it would
## stop drawing whiskers whose built place is out of view.
const REACH: float = 0.8

## Pivot of the whiskers on her left (model +X) and on her right: where each side's whisker pad is.
## Each holds that side's whiskers as its one child.
@export var left_pivot: Node3D
@export var right_pivot: Node3D

@export_range(-1.0, 1.0) var sweep: float = 0.0:
	set(value):
		sweep = value
		_apply()
@export_range(-1.0, 1.0) var spread: float = 0.0:
	set(value):
		spread = value
		_apply()
@export_range(0.0, 1.0) var droop: float = 0.0:
	set(value):
		droop = value
		_apply()
## A passing flick laid over the pose, so a twitch never fights with whatever is holding them.
var twitch_pulse: float = 0.0:
	set(value):
		twitch_pulse = value
		_apply()


## Each side's own copy of the whisker material, her left first.
var _materials: Array[ShaderMaterial] = []


func _ready() -> void:
	if left_pivot == null or right_pivot == null: return
	for pivot: Node3D in [left_pivot, right_pivot]:
		var part: MeshInstance3D = pivot.get_child(0) as MeshInstance3D
		var material: ShaderMaterial = part.get_surface_override_material(0).duplicate() as ShaderMaterial
		material.set_shader_parameter(&"side", 1.0 if pivot == left_pivot else -1.0)
		material.set_shader_parameter(&"pad", left_pivot.position)
		part.set_surface_override_material(0, material)
		part.extra_cull_margin = REACH
		_materials.append(material)
	_apply()


## Eases the whiskers to a named pose. Await the returned tween's `finished` to wait for it.
func move_to(pose_name: StringName, seconds: float = 0.2) -> Tween:
	assert(POSES.has(pose_name), "unknown whisker pose: " + pose_name)
	var pose: Vector3 = POSES[pose_name]
	var tween: Tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, ^"sweep", pose.x, seconds)
	tween.tween_property(self, ^"spread", pose.y, seconds)
	tween.tween_property(self, ^"droop", pose.z, seconds)
	return tween


## Flicks them forward twice, quickly, and lets them go back to where they were.
func twitch() -> Tween:
	var tween: Tween = create_tween()
	tween.tween_property(self, ^"twitch_pulse", 1.0, 0.05)
	tween.tween_property(self, ^"twitch_pulse", 0.0, 0.07)
	tween.tween_property(self, ^"twitch_pulse", 0.6, 0.04)
	tween.tween_property(self, ^"twitch_pulse", 0.0, 0.09)
	return tween


func _apply() -> void:
	var swept: float = clampf(sweep + TWITCH.x * twitch_pulse, -1.0, 1.0)
	var fanned: float = clampf(spread + TWITCH.y * twitch_pulse, -1.0, 1.0)
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter(&"sweep", deg_to_rad(swept * (SWEEP_FORWARD_DEGREES if swept > 0.0 else SWEEP_BACK_DEGREES)))
		material.set_shader_parameter(&"droop", deg_to_rad(droop * DROOP_DEGREES))
		material.set_shader_parameter(&"fan", 1.0 + fanned * SPREAD)
