extends Node3D
## Drives Ms Water's drawn face: mouth shape, blink, gaze and brows.
##
## The face is art projected onto the head by ../shaders/face.gdshader; this
## node turns plain values into that shader's parameters. Animate these
## properties from an AnimationPlayer, a tween or a lip-sync driver.

const Layout := preload("../assets/face_layout.gd")
## How much the irises shrink at iris_size -1 and grow at 1, as a fraction of their drawn size.
const IRIS_SHRINK: float = 0.3
const IRIS_GROW: float = 0.12
## How much the pupils shrink at pupil_size -1 and grow at 1, as a fraction of the size their shape gives them.
const PUPIL_SHRINK: float = 0.78
const PUPIL_GROW: float = 0.45

## The head mesh, whose first surface uses the face shader.
@export var head_mesh: MeshInstance3D
@export var round_pupils: bool = false

## Index into Layout.MOUTH_SHAPES.
@export var mouth: int = 0:
	set(value):
		mouth = clampi(value, 0, Layout.MOUTH_SHAPES.size() - 1)
		_push()

## 0 is fully open, 1 is shut.
@export_range(0.0, 1.0) var blink: float = 0.0:
	set(value):
		blink = clampf(value, 0.0, 1.0)
		_push()

## Where the eyes look, -1 to 1 per axis: +x is toward the model's +X, +y is up.
@export var gaze: Vector2 = Vector2.ZERO:
	set(value):
		gaze = value.clamp(-Vector2.ONE, Vector2.ONE)
		_push()

## -1 lowers the brows, 1 raises them.
@export_range(-1.0, 1.0) var brow: float = 0.0:
	set(value):
		brow = clampf(value, -1.0, 1.0)
		_push()

## -1 pulls the inner ends of the brows down (anger), 1 lifts them (sadness, worry).
@export_range(-1.0, 1.0) var brow_tilt: float = 0.0:
	set(value):
		brow_tilt = clampf(value, -1.0, 1.0)
		_push()

## Raises one brow and lowers the other: 1 lifts the brow on the model's +X side.
@export_range(-1.0, 1.0) var brow_skew: float = 0.0:
	set(value):
		brow_skew = clampf(value, -1.0, 1.0)
		_push()

## -1 shrinks the irises (shock, fear), 1 enlarges them (delight).
@export_range(-1.0, 1.0) var iris_size: float = 0.0:
	set(value):
		iris_size = clampf(value, -1.0, 1.0)
		_push()

## Her pupils, which open and close like a cat's: -1 narrow upright slits (bright light, or
## fixed on something), 0 as usually drawn, 1 wide and round (dim light, play, alarm).
@export_range(-1.0, 1.0) var pupil: float = 0.0:
	set(value):
		pupil = clampf(value, -1.0, 1.0)
		_push()

## How big her pupils are, whatever their shape: -1 pinpricks, 0 as usually drawn, 1 huge.
@export_range(-1.0, 1.0) var pupil_size: float = 0.0:
	set(value):
		pupil_size = clampf(value, -1.0, 1.0)
		_push()

## A passing blink, 0 to 1, laid over `blink`. It is separate so that a blink
## never fights with whatever is holding or easing the lids, and `blink` always
## reads as the value that was asked for.
var blink_pulse: float = 0.0:
	set(value):
		blink_pulse = clampf(value, 0.0, 1.0)
		_push()

## Extra closing of one eyelid, by screen side (x left, y right): 0 open, 1 shut. `blink` still closes both.
@export var lids: Vector2 = Vector2.ZERO:
	set(value):
		lids = value.clamp(Vector2.ZERO, Vector2.ONE)
		_push()

## Passing movements laid over the held values, like blink_pulse: a wink's lid by screen side, the
## brow dip that goes with it, and the small darts her eyes make when she is idle.
var wink_pulse: Vector2 = Vector2.ZERO:
	set(value):
		wink_pulse = value
		_push()
var brow_skew_pulse: float = 0.0:
	set(value):
		brow_skew_pulse = value
		_push()
var gaze_dart: Vector2 = Vector2.ZERO:
	set(value):
		gaze_dart = value
		_push()
var learner_gaze: Vector3 = Vector3.ZERO:
	set(value):
		if learner_gaze == value: return
		learner_gaze = value
		_push()

var _material: ShaderMaterial


func _ready() -> void:
	_material = head_mesh.get_surface_override_material(0) as ShaderMaterial
	assert(_material != null, "head_mesh needs the face ShaderMaterial on surface 0")
	_push()


## Sets the mouth by name, for example "aa" or "rest".
func set_mouth_shape(shape_name: String) -> void:
	var index: int = Layout.MOUTH_SHAPES.find(shape_name)
	assert(index >= 0, "unknown mouth shape: " + shape_name)
	mouth = index


## Blinks once, leaving `blink` as it was. Await the tween's `finished` to wait for it.
func blink_once() -> Tween:
	var tween: Tween = create_tween()
	tween.tween_property(self, ^"blink_pulse", 1.0, 0.07)
	tween.tween_interval(0.04)
	tween.tween_property(self, ^"blink_pulse", 0.0, 0.11)
	return tween


## Winks the eye on one side of the screen: the lid closes, that brow dips and she smiles, then all go back.
func wink(screen_left: bool) -> Tween:
	var lid: NodePath = ^"wink_pulse:x" if screen_left else ^"wink_pulse:y"
	var mouth_before: int = mouth
	var tween: Tween = create_tween()
	tween.tween_callback(set_mouth_shape.bind("smile"))
	tween.tween_property(self, lid, 1.0, 0.08)
	# brow_skew 1 lowers the screen-left brow.
	tween.parallel().tween_property(self, ^"brow_skew_pulse", 0.7 if screen_left else -0.7, 0.1)
	tween.tween_interval(0.3)
	tween.tween_property(self, lid, 0.0, 0.14)
	tween.parallel().tween_property(self, ^"brow_skew_pulse", 0.0, 0.16)
	tween.tween_callback(set.bind(&"mouth", mouth_before))
	return tween


func _push() -> void:
	if _material == null:
		return
	_material.set_shader_parameter(&"mouth_frame", mouth)
	var both: float = maxf(blink, blink_pulse)
	var last_frame: float = float(Layout.BLINK_FRAMES - 1)
	_material.set_shader_parameter(&"blink_frames", Vector2i(
		roundi(clampf(maxf(both, maxf(lids.x, wink_pulse.x)), 0.0, 1.0) * last_frame),
		roundi(clampf(maxf(both, maxf(lids.y, wink_pulse.y)), 0.0, 1.0) * last_frame)))
	var eyes: Vector2 = (gaze + gaze_dart).lerp(Vector2(learner_gaze.x, learner_gaze.y), learner_gaze.z)
	_material.set_shader_parameter(&"gaze_px", eyes.clamp(-Vector2.ONE, Vector2.ONE) * Layout.GAZE_RANGE_PX)
	_material.set_shader_parameter(&"brow_px", brow * Layout.BROW_RANGE_PX)
	_material.set_shader_parameter(&"brow_skew_px", clampf(brow_skew + brow_skew_pulse, -1.0, 1.0) * Layout.BROW_SKEW_RANGE_PX)
	_material.set_shader_parameter(&"brow_tilt", brow_tilt * deg_to_rad(Layout.BROW_TILT_RANGE_DEGREES))
	_material.set_shader_parameter(&"iris_scale", 1.0 + iris_size * (IRIS_GROW if iris_size > 0.0 else IRIS_SHRINK))
	var pupil_scale: float = 1.0 + pupil_size * (PUPIL_GROW if pupil_size > 0.0 else PUPIL_SHRINK)
	var radii: Vector2
	if round_pupils:
		radii = Vector2.ONE * (lerpf(25.0, 34.0 if pupil > 0.0 else 15.0, absf(pupil)))
	else:
		radii = Layout.PUPIL_RADII.lerp(Layout.PUPIL_WIDE_RADII if pupil > 0.0 else Layout.PUPIL_SLIT_RADII, absf(pupil))
	_material.set_shader_parameter(&"pupil_radii", radii * pupil_scale)
