extends Resource
## Dimensions of one character's rig, in skeleton space (Y up, Z front).

## Height of the head model's origin over the body model's origin, and uniform scale of its mount.
@export var head_lift: float = 0.0
@export var head_scale: float = 1.0
@export var ground_y: float = 0.0
## Point on the mouth for the speech bubble, in head model space.
@export var mouth_anchor: Vector3 = preload("../assets/face_layout.gd").FACE_PLACES["mouth"][0]
## Eye and nose anchors in head model space. Empty when the rig has no facial landmarks.
@export var face_anchors: PackedVector3Array = []
## Thickness of a seated cat's wrist at the start of the paw, in skeleton space.
@export var paw_radius: float = 0.0
## How far this build's moves carry it, in head radii: the top of a hop, a full crouch, a sway, and on all fours how
## far the hips drop and move back and how far behind them the ankles lie. The numbers here are Ms Water's.
@export var hop_height: float = 1.5
@export var crouch_drop: float = 0.45
@export var sway_shift: float = 0.14
@export var all_fours_drop: float = 1.33
@export var all_fours_back: float = 0.2
@export var all_fours_ankle_back: float = 1.05
## How high the wrists stand off the floor there, and how far the feet lift on the way so that the toes clear it.
@export var all_fours_wrist_up: float = 0.14
@export var all_fours_toe_lift: float = 0.0
## A step against Ms Water's: its length and lift by this, its time by the square root, as a shorter leg swings.
@export var stride: float = 1.0
## How much of a small bend or twist is one hinge at her waist, which a sash hides, and not spread along her back.
@export_range(0.0, 1.0) var waist_hinge: float = 1.0
## How much of every head movement her neck takes; her head does the rest.
@export var neck_share: float = 0.35
## How far she can look up, against Ms Water. A big head on a short neck comes down on her back sooner.
@export var look_up: float = 1.0
## How far the middle of the tail keeps off the floor.
@export var tail_off_floor: float = 0.228
## From the wrist to the middle of the palm.
@export var paw_palm: float = 0.38
## How much an arm too short for a place on the face may stretch, as a share of its length.
@export var face_reach_stretch: float = 0.0
## Places on this face as FACE_PLACES has them; empty uses Ms Water's.
@export var face_places: Dictionary[String, Array] = {}
## Down per unit forward along the seated thigh.
@export var seated_thigh_slope: float = 0.0
## Godot keeps where a bone starts. The last bone of a hanging chain needs its true length.
@export var bone_lengths: Dictionary[String, float] = {}
## Body cross-sections from collar to hem: (height, half-width along X, half-depth along Z, centre Z).
@export var robe_rings: Array[Vector4] = []
## Height where hanging skirt chains start.
@export var skirt_top_y: float = 0.0
## How far each arm turns down from its built pose to hang at dial zero, about the front-to-back axis.
@export var arm_built_raise_degrees: float = 0.0
## Align the upper arm with the physical elbow plane when holding the pointer.
var align_hold_elbow: bool = false
## Chest and collar for necklace clearance. Each height has a centre Z and a row of distances from
## that centre. The angles run from chest_first_angle in steps of chest_angle_step, in degrees
## round from the front. chest_surface stores chest_angles distances per row, one row after another.
@export var chest_heights: PackedFloat32Array = []
@export var chest_centre_z: PackedFloat32Array = []
@export var chest_first_angle: float = 0.0
@export var chest_angle_step: float = 0.0
@export var chest_angles: int = 0
@export var chest_surface: PackedFloat32Array = []


## The nod a head on this neck really makes when asked for `nod`. The eyes have to do the rest.
func nodded(nod: float) -> float:
	return nod * look_up if nod > 0.0 else nod
