extends "ms_water_body_layout.gd"
## Bind the built Ms Water dimensions to the motion rig. Both source builds and the pinned cast
## cache supply the same generated layout script.

const Built := preload("../assets/body_layout.gd")
const Face := preload("../assets/face_layout.gd")


func _init() -> void:
	for feature: String in ["eye_her_left", "eye_her_right", "nose"]:
		var anchor: Vector3 = Face.FACE_PLACES[feature][0]
		face_anchors.append(anchor)
	head_lift = Built.HEAD_LIFT
	ground_y = Built.GROUND_Y
	bone_lengths = Built.BONE_LENGTHS
	robe_rings = Built.ROBE_RINGS
	skirt_top_y = Built.SKIRT_TOP_Y
	arm_built_raise_degrees = Built.ARM_BUILT_RAISE_DEGREES
	chest_heights = Built.CHEST_HEIGHTS
	chest_centre_z = Built.CHEST_CENTRE_Z
	chest_first_angle = Built.CHEST_FIRST_ANGLE
	chest_angle_step = Built.CHEST_ANGLE_STEP
	chest_angles = Built.CHEST_ANGLES
	chest_surface = Built.CHEST_SURFACE
