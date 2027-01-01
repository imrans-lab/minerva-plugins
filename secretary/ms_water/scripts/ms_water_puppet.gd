extends Node

const BodySide = preload("body_side.gd").BodySide
const MsWater = preload("ms_water.gd")
const MsWaterBody = preload("body_mechanics.gd").MsWaterBody
const MsWaterEars = preload("ms_water_ears.gd")
const MsWaterFace = preload("ms_water_face.gd")
const MsWaterWhiskers = preload("ms_water_whiskers.gd")
## Ms Water's controls as named channels, each a dial from -1 (or 0) to 1.
##
## The table in channels() is the one place a control is defined: its name, its
## range, what it means and which property it drives. Left and right are as you
## see her on screen when she faces you. The mouth and the tail's resting shape
## are named choices, not dials.

const Layout := preload("../assets/face_layout.gd")


class Channel:
	var name: StringName
	## Which of her controllers the property is on: &"face", &"ears", &"whiskers", &"body", or a part of
	## her body: &"arm_left" and &"arm_right" (by screen side), &"tail" or &"clothes".
	var target: StringName
	var path: NodePath
	## The property's value when the channel is at 1.
	var scale: float
	## Lowest allowed value; the highest is always 1.
	var low: float
	var about: String

	func _init(p_name: StringName, p_target: StringName, p_path: NodePath, p_scale: float, p_low: float, p_about: String) -> void:
		name = p_name
		target = p_target
		path = p_path
		scale = p_scale
		low = p_low
		about = p_about


@export var character: MsWater

var face: MsWaterFace:
	get:
		return character.face
var whiskers: MsWaterWhiskers:
	get:
		return character.whiskers
var ears: MsWaterEars:
	get:
		return character.ears
var body: MsWaterBody:
	get:
		return character.body

## One arm's channels, written once for both arms. Each row is the channel's name, the arm's own dial
## (see BodyArm), the lowest value, and what it means; the name and the meaning have the side of the
## screen filled in. The arm on screen left is her right arm, and the other way round.
## 1 is the whole of an arm dial's range, about a fifth beyond a limber person (BodyArm says the degrees).
const ARM_ROWS: Array = [
	["arm_%s_raise", ^"raise", -0.15, "screen-%s arm raised out to the side: 0 hanging, 0.6 level, 1 raised 40 degrees above level (100 from hanging; higher would pass into her head)"],
	["arm_%s_forward", ^"forward", -1.0, "screen-%s arm: 1 swung round to her front 125 degrees (past straight ahead, across her), -1 swung straight back 80 degrees"],
	["arm_%s_bend", ^"bend", 0.0, "screen-%s elbow: 0 straight, 1 bent 155 degrees so the forearm comes forward"],
]
const HAND_ROWS: Array = [
	["arm_%s_twist", ^"twist", -1.0, "screen-%s upper arm rolled 110 degrees each way: 1 the elbow folds the forearm in and up toward her head, -1 behind her"],
	["hand_%s_twist", ^"hand:x", -1.0, "screen-%s wrist rolled about the forearm, 110 degrees each way"],
	["hand_%s_bend", ^"hand:y", -1.0, "screen-%s wrist: 1 bent toward the palm, -1 toward the back of the paw, 90 degrees each way"],
	["hand_%s_side", ^"hand:z", -1.0, "screen-%s wrist bent sideways in the plane of the palm, as a stick is aimed: 1 toward the thumb 30 degrees, -1 toward the little finger 40 degrees"],
	["hand_%s_thumb", ^"thumb", -1.0, "screen-%s thumb: -1 held out, 0 relaxed, 1 folded across the palm"],
	["hand_%s_index", ^"fingers:x", -1.0, "screen-%s index finger: -1 straight, 0 relaxed, 1 curled"],
	["hand_%s_middle", ^"fingers:y", -1.0, "screen-%s middle finger: -1 straight, 0 relaxed, 1 curled"],
	["hand_%s_ring", ^"fingers:z", -1.0, "screen-%s ring finger: -1 straight, 0 relaxed, 1 curled"],
	["hand_%s_little", ^"fingers:w", -1.0, "screen-%s little finger: -1 straight, 0 relaxed, 1 curled"],
]
## Her bones are posed from the dials of these (see MsWaterBody.pose_now).
const POSED_FROM: Array[StringName] = [&"body", &"arm_left", &"arm_right"]

static var _channels: Array[Channel] = []


static func channels() -> Array[Channel]:
	if _channels.is_empty():
		_channels = [
			Channel.new(&"gaze_x", &"face", ^"gaze:x", 1.0, -1.0, "eyes: -1 screen left, 1 screen right"),
			Channel.new(&"gaze_y", &"face", ^"gaze:y", 1.0, -1.0, "eyes: -1 down, 1 up"),
			Channel.new(&"blink", &"face", ^"blink", 1.0, 0.0, "eyelids: 0 open, 1 shut"),
			Channel.new(&"eye_left_lid", &"face", ^"lids:x", 1.0, 0.0, "screen-left eyelid on its own: 0 open, 1 shut"),
			Channel.new(&"eye_right_lid", &"face", ^"lids:y", 1.0, 0.0, "screen-right eyelid on its own: 0 open, 1 shut"),
			Channel.new(&"brow", &"face", ^"brow", 1.0, -1.0, "brows: -1 lowered, 1 raised"),
			Channel.new(&"brow_tilt", &"face", ^"brow_tilt", 1.0, -1.0, "brows: -1 inner ends down (angry), 1 inner ends up (sad)"),
			Channel.new(&"brow_skew", &"face", ^"brow_skew", 1.0, -1.0, "brows: 1 screen-right brow up and screen-left down, -1 the reverse"),
			Channel.new(&"iris_size", &"face", ^"iris_size", 1.0, -1.0, "irises: -1 small (shock), 1 large (delight)"),
			Channel.new(&"pupil", &"face", ^"pupil", 1.0, -1.0, "pupils, like a cat's: -1 narrow upright slits, 0 as usual, 1 wide and round"),
			Channel.new(&"pupil_size", &"face", ^"pupil_size", 1.0, -1.0, "pupil size, whatever their shape: -1 pinpricks, 0 as usual, 1 huge"),
			Channel.new(&"head_turn", &"body", ^"head_turn", 1.0, -1.0, "head: -1 turned to screen left, 1 to screen right, 100 degrees each way (looking back over her shoulder)"),
			Channel.new(&"head_nod", &"body", ^"head_nod", 1.0, -1.0, "head: -1 chin down, 1 chin up, 65 degrees each way"),
			Channel.new(&"head_tilt", &"body", ^"head_tilt", 1.0, -1.0, "head: -1 tipped to screen left, 1 to screen right, 55 degrees each way"),
			# The ear on screen left is her right ear, and the other way round.
			Channel.new(&"whisker_sweep", &"whiskers", ^"sweep", 1.0, -1.0, "whiskers: -1 pulled back along her cheeks, 1 swept forward"),
			Channel.new(&"whisker_spread", &"whiskers", ^"spread", 1.0, -1.0, "whiskers: -1 bunched together, 1 fanned out"),
			Channel.new(&"whisker_droop", &"whiskers", ^"droop", 1.0, 0.0, "whiskers: 1 drooping"),
			Channel.new(&"ear_left_back", &"ears", ^"right:x", 90.0, -1.0, "screen-left ear: -1 leaning forward, 1 laid back"),
			Channel.new(&"ear_left_out", &"ears", ^"right:y", 90.0, -1.0, "screen-left ear: -1 swung in, 1 swung out to the side"),
			Channel.new(&"ear_left_turn", &"ears", ^"right:z", 120.0, -1.0, "screen-left ear: 1 opening turned outward and back"),
			Channel.new(&"ear_right_back", &"ears", ^"left:x", 90.0, -1.0, "screen-right ear: -1 leaning forward, 1 laid back"),
			Channel.new(&"ear_right_out", &"ears", ^"left:y", 90.0, -1.0, "screen-right ear: -1 swung in, 1 swung out to the side"),
			Channel.new(&"ear_right_turn", &"ears", ^"left:z", 120.0, -1.0, "screen-right ear: 1 opening turned outward and back"),
		]
		# Each arm's channels are written once (ARM_ROWS, HAND_ROWS) and made for both sides of the screen.
		for rows: Array in [ARM_ROWS, HAND_ROWS]:
			for screen: String in ["left", "right"]:
				for row: Array in rows:
					var pattern: String = row[0]
					var property: NodePath = row[1]
					var minimum: float = row[2]
					var about: String = row[3]
					_channels.append(Channel.new(StringName(pattern % screen), StringName("arm_" + screen), property, 1.0, minimum, about % screen))
		_channels.append_array([
			# Her back's dials: 1 is the whole of a range, however many degrees that is (MsWaterBody).
			Channel.new(&"body_lean", &"body", ^"lean", 1.0, -1.0, "bend at the waist, mostly low in her back: 1 forward 100 degrees (a deep bow), -1 back 40 degrees (-0.2 is 20 back, as 0.2 is 20 forward)"),
			Channel.new(&"body_lean_side", &"body", ^"lean_side", 1.0, -1.0, "bend at the waist to the side, mostly low in her back: -1 toward screen left, 1 toward screen right, 50 degrees each way"),
			Channel.new(&"body_twist", &"body", ^"twist", 1.0, -1.0, "chest turned, the turn spread along her back: -1 to screen left, 1 to screen right, 60 degrees each way"),
			Channel.new(&"body_crouch", &"body", ^"crouch", 1.0, 0.0, "knees: 0 standing, 1 bent low with her feet where they were"),
			Channel.new(&"body_hop", &"body", ^"hop", 1.0, 0.0, "height off the ground: 0 standing, 1 the top of a jump"),
			Channel.new(&"tail_bristle", &"tail", ^"bristle", 1.0, 0.0, "fur on her tail: 0 lying flat, 1 standing on end"),
			Channel.new(&"body_arch", &"body", ^"arch", 1.0, -1.0, "her back curved evenly along its length: 1 rounded forward 90 degrees in all (arched upward when she is on all fours), -1 hollowed back 60 degrees"),
			Channel.new(&"body_arch_side", &"body", ^"arch_side", 1.0, -1.0, "her back curved evenly along its length to the side: -1 toward screen left, 1 toward screen right, 50 degrees in all each way"),
			Channel.new(&"body_all_fours", &"body", ^"all_fours", 1.0, 0.0, "0 standing, 1 down on all fours with her paws on the floor"),
			Channel.new(&"body_hunch", &"body", ^"hunch", 1.0, 0.0, "shoulders: 0 as she stands, 1 hunched up with her chest rounded forward"),
			Channel.new(&"shoes", &"body", ^"shoes", 1.0, 0.0, "0 barefoot, 1 in her slip-on heels (her paws tip forward and she stands a little taller)"),
			Channel.new(&"body_stance", &"body", ^"stance", 1.0, 0.0, "feet: 0 together, 1 apart"),
			Channel.new(&"body_spin", &"body", ^"spin", 1.0, -1.0, "whole body turned on the spot: 1 is one full turn toward screen right, 0.5 has her back to you"),
			Channel.new(&"body_sway", &"body", ^"sway", 1.0, -1.0, "weight shifted: -1 hips toward screen left, 1 toward screen right, chest leaning back the other way"),
			Channel.new(&"skirt_hold", &"clothes", ^"skirt_hold", 1.0, 0.0, "sides of her skirt drawn out, as held for a curtsey"),
			Channel.new(&"tail_swing", &"tail", ^"swing", 1.0, -1.0, "tail bent along its length: -1 toward screen left, 1 toward screen right, seen from her front"),
			Channel.new(&"tail_lift", &"tail", ^"lift", 1.0, -1.0, "tail: -1 drooping a little, 1 raised a little"),
			Channel.new(&"tail_coil", &"tail", ^"coil", 1.0, -1.0, "tail curled up on itself, tightest at the tip; the sign picks which way"),
			Channel.new(&"tail_aim", &"tail", ^"aim", 1.0, -1.0, "tail root, without bending the tail: -1 straight out to screen left, 1 to screen right, seen from her front"),
		])
	return _channels


static func channel(channel_name: StringName) -> Channel:
	for candidate: Channel in channels():
		if candidate.name == channel_name:
			return candidate
	return null


static func channel_names() -> PackedStringArray:
	var names: PackedStringArray = []
	for candidate: Channel in channels():
		names.append(candidate.name)
	return names


func value(channel_name: StringName) -> float:
	var found: Channel = channel(channel_name)
	var amount: float = _node(found).get_indexed(found.path)
	return amount / found.scale


## Moves channels to new values over `seconds`, all together. Returns the tween
## to await, or null when nothing needs time (no channels, or zero seconds).
func ease_to(targets: Dictionary[StringName, float], seconds: float) -> Tween:
	if targets.is_empty():
		return null
	if seconds <= 0.0:
		var posed: bool = false
		for channel_name: StringName in targets:
			var found: Channel = channel(channel_name)
			_node(found).set_indexed(found.path, targets[channel_name] * found.scale)
			posed = posed or found.target in POSED_FROM
		if posed:
			body.pose_now()
		return null
	# On the physics clock, like everything else that moves her bones (see MsWaterBody._physics_process).
	var tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).set_parallel().set_trans(Tween.TRANS_SINE)
	for channel_name: StringName in targets:
		var found: Channel = channel(channel_name)
		tween.tween_property(_node(found), found.path, targets[channel_name] * found.scale, seconds)
	return tween


## Every channel's current value and the mouth shape, for replies.
func state() -> Dictionary:
	var values: Dictionary = {}
	for candidate: Channel in channels():
		values[String(candidate.name)] = snappedf(value(candidate.name), 0.01)
	values["mouth"] = Layout.MOUTH_SHAPES[face.mouth]
	values["tail_shape"] = body.tail.shape
	values["tail_reach"] = body.tail.reach_place
	for screen: String in ["left", "right"]:
		values["paw_" + screen] = body.limbs.arm(BodySide.on_screen(screen)).reach_place
	# Where she stands on the stage, and which way she faces in degrees, over -180 and up to 180: 0 the front, 90 screen right, -90 screen left, 180 her back to you.
	values["place"] = {"x": snappedf(body.place.x, 0.01), "z": snappedf(body.place.y, 0.01)}
	values["facing_degrees"] = snappedf(-wrapf(-rad_to_deg(body.heading), -180.0, 180.0), 0.1)
	values["walking"] = body.walk.walking()
	return values


func _node(found: Channel) -> Object:
	match found.target:
		&"ears":
			return ears
		&"whiskers":
			return whiskers
		&"body":
			return body
		&"arm_left":
			return body.limbs.arm(BodySide.on_screen("left"))
		&"arm_right":
			return body.limbs.arm(BodySide.on_screen("right"))
		&"tail":
			return body.tail
		&"clothes":
			return body.clothes
		_:
			return face
