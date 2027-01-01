extends RefCounted

const MsWaterEars = preload("ms_water_ears.gd")
const MsWaterPuppet = preload("ms_water_puppet.gd")
const MsWaterTail = preload("body_mechanics.gd").MsWaterTail
const MsWaterWhiskers = preload("ms_water_whiskers.gd")
## Her named poses, as "set" payloads of channel values: where her eyes and head can look, arm and
## hand shapes, ear and whisker poses, tail shapes, and her emotions. The puppet uses these dials.

const NEUTRAL: Dictionary = {
	"brow": 0.0, "brow_tilt": 0.0, "brow_skew": 0.0, "blink": 0.0, "iris_size": 0.0, "pupil": 0.0, "pupil_size": 0.0, "mouth": "rest",
	"gaze_x": 0.0, "gaze_y": 0.0, "head_nod": 0.0, "head_tilt": 0.0, "ears": "neutral", "whiskers": "neutral",
}
## Hand shapes as finger curls: thumb, index, middle, ring, little (-1 straight or held out, 0 relaxed, 1 curled).
const HAND_POSES: Dictionary[String, Array] = {
	"relaxed": [0.0, 0.0, 0.0, 0.0, 0.0],
	"open": [-0.6, -1.0, -1.0, -1.0, -1.0],
	"fist": [0.9, 1.0, 1.0, 1.0, 1.0],
	"point": [0.9, -1.0, 1.0, 1.0, 1.0],
	"finger_gun": [-1.0, -1.0, 1.0, 1.0, 1.0],
	"thumbs_up": [-1.0, 1.0, 1.0, 1.0, 1.0],
	"peace": [0.9, -1.0, -1.0, 1.0, 1.0],
	"claws": [-1.0, 0.45, 0.45, 0.45, 0.45],
}
const HAND_DIALS: PackedStringArray = ["thumb", "index", "middle", "ring", "little"]
## What each emotion changes from NEUTRAL.
const EMOTIONS: Dictionary[String, Dictionary] = {
	"neutral": {},
	"happy": {"brow": 0.3, "mouth": "smile"},
	"excited": {"brow": 0.8, "iris_size": 0.8, "mouth": "aa", "head_nod": 0.057692, "ears": "alert", "whiskers": "forward"},
	"sad": {"brow": -0.2, "brow_tilt": 1.0, "blink": 0.3, "mouth": "pout", "gaze_y": -0.6, "head_nod": -0.153846, "ears": "droop", "whiskers": "droop"},
	# Eyes stay fully open: half-closed lids with her long lashes read as flirtatious, not angry.
	"angry": {"brow": -1.0, "brow_tilt": -1.0, "iris_size": -0.45, "mouth": "hiss", "gaze_y": 0.3, "head_nod": -0.134615, "ears": "back", "whiskers": "back"},
	"scared": {"brow": 1.0, "brow_tilt": 0.8, "iris_size": -1.0, "mouth": "grimace", "head_nod": 0.076923, "ears": "back", "whiskers": "back"},
	"surprised": {"brow": 1.0, "iris_size": -0.6, "mouth": "oo", "ears": "alert", "whiskers": "forward"},
	"disgusted": {"brow": -0.6, "brow_tilt": -0.5, "brow_skew": 0.6, "blink": 0.35, "mouth": "frown", "gaze_x": -0.7, "head_tilt": -0.145455, "ears": "airplane", "whiskers": "back"},
	"worried": {"brow": 0.5, "brow_tilt": 0.9, "mouth": "pout", "head_tilt": 0.072727, "ears": "droop", "whiskers": "droop"},
	"confused": {"brow": 0.2, "brow_skew": 1.0, "mouth": "mbp", "head_tilt": 0.218182, "ears": "listen_left"},
	"thinking": {"brow": 0.1, "brow_skew": 0.5, "mouth": "mbp", "gaze_x": -0.7, "gaze_y": 0.8, "head_tilt": -0.109091},
	"stern": {"brow": -0.8, "brow_tilt": -0.4, "mouth": "frown"},
	"sleepy": {"brow": -0.3, "brow_tilt": 0.3, "blink": 0.6, "head_nod": -0.115385, "ears": "droop", "whiskers": "droop"},
}


## Every named pose: verb -> pose name -> a "set" payload.
static func build(_seated_student: bool = false) -> Dictionary[String, Dictionary]:
	var poses: Dictionary[String, Dictionary] = {}
	poses["look"] = {
		"forward": {"gaze_x": 0.0, "gaze_y": 0.0},
		"left": {"gaze_x": -1.0, "gaze_y": 0.0},
		"right": {"gaze_x": 1.0, "gaze_y": 0.0},
		"up": {"gaze_x": 0.0, "gaze_y": 1.0},
		"down": {"gaze_x": 0.0, "gaze_y": -1.0},
	}
	poses["head"] = {
		"forward": {"head_turn": 0.0, "head_nod": 0.0, "head_tilt": 0.0},
		"left": {"head_turn": -0.315, "head_nod": 0.0, "head_tilt": 0.0},
		"right": {"head_turn": 0.315, "head_nod": 0.0, "head_tilt": 0.0},
		"up": {"head_turn": 0.0, "head_nod": 0.269231, "head_tilt": 0.0},
		"down": {"head_turn": 0.0, "head_nod": -0.269231, "head_tilt": 0.0},
		"tilt_left": {"head_tilt": -0.363636},
		"tilt_right": {"head_tilt": 0.363636},
	}
	# Pointing is a whole-arm pose toward one side of the screen; it does not aim at a target.
	var rest: Dictionary = _arms(0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	var arms: Dictionary = {
		"rest": rest,
		"point_left": _arms(0.72, 0.16, 0.0, 0.0, 0.0, 0.0),
		"point_right": _arms(0.0, 0.0, 0.0, 0.72, 0.16, 0.0),
		"open": _arms(0.35, 0.192, 0.212903, 0.35, 0.192, 0.212903),
		"up": _arms(0.95, 0.064, 0.070968, 0.95, 0.064, 0.070968),
		"paw_up_left": _arms(0.99, 0.39, 0.08, 0.0, 0.0, 0.0).merged({"arm_left_twist": -1.0}, true),
	}
	poses["arms"] = arms
	# A hand shape for one hand by screen side, or for both.
	for verb: String in ["hand_left", "hand_right", "hands"]:
		var shapes: Dictionary = {}
		for shape: String in HAND_POSES:
			var payload: Dictionary = {}
			for hand: String in (["hand_left", "hand_right"] if verb == "hands" else [verb]):
				for i: int in HAND_DIALS.size():
					payload["%s_%s" % [hand, HAND_DIALS[i]]] = HAND_POSES[shape][i]
			shapes[shape] = payload
		poses[verb] = shapes
	var tail_poses: Dictionary = {}
	for shape: String in MsWaterTail.SHAPES:
		tail_poses[shape] = {"tail_shape": shape}
	poses["tail_pose"] = tail_poses
	# Ear poses have one owner, MsWaterEars; here they are restated as channel values.
	var ear_poses: Dictionary = {}
	for pose_name: StringName in MsWaterEars.POSES:
		var pose: Vector3 = MsWaterEars.POSES[pose_name]
		ear_poses[String(pose_name)] = _ear_payload(pose, pose)
	ear_poses["listen_left"] = _ear_payload(MsWaterEars.LISTEN, Vector3.ZERO)
	ear_poses["listen_right"] = _ear_payload(Vector3.ZERO, MsWaterEars.LISTEN)
	poses["ears"] = ear_poses
	# Whisker poses have one owner too, MsWaterWhiskers.
	var whisker_poses: Dictionary = {}
	for pose_name: StringName in MsWaterWhiskers.POSES:
		var pose: Vector3 = MsWaterWhiskers.POSES[pose_name]
		whisker_poses[String(pose_name)] = {"whisker_sweep": pose.x, "whisker_spread": pose.y, "whisker_droop": pose.z}
	poses["whiskers"] = whisker_poses

	# An emotion is a whole expression: the neutral state with some parts changed,
	# so moving from one emotion to another never leaves a leftover. Head turn is
	# not part of an emotion. "ears" and "whiskers" name poses from above.
	var emotions: Dictionary = {}
	for emotion: String in EMOTIONS:
		var payload: Dictionary = NEUTRAL.merged(EMOTIONS[emotion], true)
		var ears: Dictionary = ear_poses[payload["ears"]]
		payload.merge(ears)
		payload.erase("ears")
		var whiskers: Dictionary = whisker_poses[payload["whiskers"]]
		payload.merge(whiskers)
		payload.erase("whiskers")
		emotions[emotion] = payload
	poses["emotion"] = emotions
	return poses


## Arm and wrist dials merged with a named hand shape for one hand.
static func with_hand(hand: String, shape: String, dials: Dictionary[StringName, float]) -> Dictionary[StringName, float]:
	var out: Dictionary[StringName, float] = dials.duplicate()
	for i: int in HAND_DIALS.size():
		out[StringName("%s_%s" % [hand, HAND_DIALS[i]])] = HAND_POSES[shape][i]
	return out


## Ear poses in degrees for her left and right ears, as channel values. Her left ear is on screen right.
static func _ear_payload(her_left: Vector3, her_right: Vector3) -> Dictionary:
	var payload: Dictionary = {}
	var parts: PackedStringArray = ["back", "out", "turn"]
	for axis: int in 3:
		for screen_side: String in ["left", "right"]:
			var degrees: float = (her_right if screen_side == "left" else her_left)[axis]
			var channel_name: String = "ear_%s_%s" % [screen_side, parts[axis]]
			payload[channel_name] = degrees / MsWaterPuppet.channel(StringName(channel_name)).scale
	return payload


## Arm poses as channel values: raise, forward and bend for the screen-left arm, then the screen-right arm.
static func _arms(left_raise: float, left_forward: float, left_bend: float, right_raise: float, right_forward: float, right_bend: float) -> Dictionary:
	return {
		"arm_left_raise": left_raise, "arm_left_forward": left_forward, "arm_left_bend": left_bend,
		"arm_right_raise": right_raise, "arm_right_forward": right_forward, "arm_right_bend": right_bend,
		# A named arm pose is the whole arm: any roll of the upper arm or turn of the wrist is undone.
		"arm_left_twist": 0.0, "arm_right_twist": 0.0, "hand_left_twist": 0.0, "hand_left_bend": 0.0, "hand_left_side": 0.0, "hand_right_twist": 0.0, "hand_right_bend": 0.0, "hand_right_side": 0.0,
	}
