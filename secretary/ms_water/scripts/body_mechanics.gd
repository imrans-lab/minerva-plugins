extends RefCounted
## The mutually referring bone, limb, cloth and tail controllers.

const BodyArm = preload("body_arm.gd")
const BodyArmPosture = preload("body_arm_posture.gd")
const BodyLeg = preload("body_leg.gd")
const BodySide = preload("body_side.gd").BodySide
const ClothOnLimb = preload("cloth_on_limb.gd")
const Gait = preload("gait.gd").Gait
const MsWaterBodyLayout = preload("ms_water_body_layout.gd")
const MsWaterBones = preload("ms_water_bones.gd")
const MsWaterChain = preload("ms_water_chain.gd")
const MsWaterCloth = preload("ms_water_cloth.gd")
const MsWaterRoom = preload("ms_water_room.gd")
const RingedShape = preload("ringed_shape.gd")
const TorsoSurface = preload("torso_surface.gd")


class MsWaterBody extends Node:
	@export var simulate_cloth: bool = false
	## An idle preview samples bones and contacts once per displayed pose.
	var idle_preview_interval: float = 0.0
	var _preview_elapsed: float = 0.0
	var _preview_cloth_steps: int = 0
	## Poses Ms Water's body by turning bones: her head, her waist and hips, and through its parts her
	## arms, hands and legs (MsWaterLimbs), her tail (MsWaterTail) and her clothes (MsWaterClothes on
	## bones, MsWaterClothShapes for simulated cloth).
	##
	## This is the middle of it: the whole-body dials, the order in which everything is posed on the
	## physics clock, her place on the stage, and her whole-body moves.
	##
	## A dial is a plain value that holds until changed. Hers run -1 to 1, or 0 to 1 where only one way
	## makes sense; her parts' dials (an arm's, her tail's) say their own ranges. She
	## is posed from all her dials at the start of every physics step, so changing one during a step
	## shows on the next. A caller that changes dials outside a physics step and wants her posed before
	## the next one (a still capture, a cue that takes no time) calls pose_now().
	##
	## Left and right here are HER left and right (her left is model +X); the puppet's channel table
	## renames them to screen sides. Turns are described about model-space axes as they lie in the
	## rest pose, so the same numbers suit both sides.

	## Optional stage-owned rigid prop contact, after dials and before secondary chains.
	signal posed

	const Turn := MsWaterBones.Turn
	const FRONT: Vector3 = MsWaterBones.FRONT

	## Her back is a chain of six bones from her hips to the base of her neck, bottom first. Her back's own dials turn every joint of it, each by its share, so a
	## big bend is a curve and not a hinge. Breathing, a hunch and a sway turn only WAIST_JOINT and
	## RIBS_JOINT, the joints at the bottom of her waist and below her ribs.
	const SPINE_CHAIN: PackedStringArray = ["Spine", "Spine2", "Spine3", "Spine4", "Spine5", "Chest"]
	const WAIST_JOINT: int = 0
	const RIBS_JOINT: int = 3
	## Her back's dials at 1 and at -1, in degrees in all, about a fifth beyond a limber person ("human++":
	## she is a cat). A bend at the waist (lean, lean_side): forward, back and to each side.
	const BEND_FORWARD_DEGREES: float = 100.0
	const BEND_BACK_DEGREES: float = 40.0
	const BEND_SIDE_DEGREES: float = 50.0
	## An arch along her whole back (arch, arch_side): rounded forward, hollowed back, and to each side.
	const ARCH_ROUND_DEGREES: float = 90.0
	const ARCH_HOLLOW_DEGREES: float = 60.0
	const ARCH_SIDE_DEGREES: float = 50.0
	const TWIST_DEGREES: float = 60.0
	## A bend at the waist forward or back is taken at the bottom joint alone up to WAIST_HINGE_DEGREES
	## either way, which is all she could bend before, so a small bend is exactly what it always was;
	## what is beyond is shared along her back by BEND_SHARES, bottom joint first. Out to that old limit
	## a bend back is as many degrees for each step of the dial as a bend forward (lean -0.2 is 20
	## degrees back), so a lean that eases through upright moves as it always did; the remaining 20
	## degrees back are spread over -0.2 to -1. A twist, likewise, is taken at the bottom joint alone up
	## to TWIST_HINGE_DEGREES, all she could twist before (her skirt, sash and bow turn with that joint),
	## and what is beyond is shared evenly. A sideways bend is shared by SIDE_SHARES from the start. Both
	## bends are mostly low down, as a person bends from the small of the back; the bottom joint takes
	## less of a sideways bend, as the robe there folds on the inside of it. An arch is shared evenly
	## (ARCH_SHARE). So at 1, forward, the joints take 32, 24, 17, 12, 9 and 6 degrees.
	const WAIST_HINGE_DEGREES: float = 20.0
	const TWIST_HINGE_DEGREES: float = 30.0
	const BEND_SHARES: PackedFloat64Array = [0.15, 0.30, 0.21, 0.15, 0.11, 0.08]
	const SIDE_SHARES: PackedFloat64Array = [0.20, 0.24, 0.18, 0.15, 0.12, 0.11]
	const ARCH_SHARE: float = 1.0 / 6.0
	## From this bend forward at the waist on, an arm hanging at rest hangs plumb (see arm_unleaned_degrees).
	const ARM_PLUMB_DEGREES: float = 60.0
	## Across a sideways bend the arm on the outside keeps this share of the bend (hung_arm), and which
	## arm is on the inside changes over this much bend either side of upright, so nothing jumps.
	const OUTSIDE_ARM_KEEPS: float = 0.5
	const ARM_SIDE_BLEND_DEGREES: float = 10.0
	## Head movement for a value of 1 (and -1), about a fifth beyond a limber person ("human++"). The nod is
	## the same each way (a person's is about 50 down and 60 up), so a nod through level is as smooth as any.
	const HEAD_TURN_DEGREES: float = 100.0
	## The rig's maximum includes a fifth beyond a limber person's turn.
	const COMFORTABLE_HEAD_TURN_DEGREES: float = HEAD_TURN_DEGREES / 1.2
	const HEAD_NOD_DEGREES: float = 65.0
	const HEAD_TILT_DEGREES: float = 55.0
	## A sway of 1 shifts her hips toward her left (MsWaterBodyLayout.sway_shift) and leans her chest this far back the other way.
	const SWAY_LEAN_DEGREES: float = 7.0
	## One breath: how far her chest rises, her shoulders lift and her chest tips back.
	const BREATH_RISE: float = 0.02
	const BREATH_SHOULDER_DEGREES: float = 2.5
	const BREATH_TIP_DEGREES: float = 1.2
	## On all fours she kneels: her thighs go straight down from her hips to her knees on the floor and
	## her shins lie back along it, so her legs stay inside her skirt, which hangs over her thighs. How
	## far her hips tip forward, and how far her head lifts to look ahead. The distances go with her build
	## (MsWaterBodyLayout.all_fours_drop and those after it).
	const ALL_FOURS_PITCH_DEGREES: float = 78.0
	const ALL_FOURS_HEAD_DEGREES: float = 96.0
	## A hunch of 1 lifts her shoulders this far and rounds her chest forward this far, in degrees.
	const HUNCH_SHOULDER_DEGREES: float = 20.0
	const HUNCH_CHEST_DEGREES: float = 12.0
	## How far each leg swings out from straight down for a stance of 1.
	const STANCE_DEGREES: float = 15.0
	## In her heels, how much taller she stands. The heel mesh uses this height and BodyLeg.HEEL_PITCH_DEGREES.
	const HEEL_RISE: float = 0.18
	## The tail's chain and the cloth's chains are advanced in fixed steps so the same cue always gives the same motion.
	const CHAIN_STEP_SECONDS: float = 1.0 / 120.0
	## A twirl: the crouch before it, the turn, and how long her tail takes to go up and come down when she
	## lifts it clear of something in the room (see twirl).
	const TWIRL_CROUCH_SECONDS: float = 0.16
	const TWIRL_TURN_SECONDS: float = 0.9
	const TAIL_RAISE_SECONDS: float = 0.25
	const TAIL_LOWER_SECONDS: float = 0.3
	## How long a whole-body move takes to send her tail straight out behind her.
	const START_SHAPE_SECONDS: float = 0.3

	@export var skeleton: Skeleton3D
	@export var body_layout: MsWaterBodyLayout
	## Sits under the Head bone's attachment. It cancels the bone's rest offset and scales the head model.
	@export var head_mount: Node3D
	@export var head_geometry: Node3D
	@export var gaze_target: Node3D
	var head_bounds: AABB
	## The arms hang closer to her sides when idle, with their elbows barely bent.
	@export var left_idle_arm: BodyArmPosture = BodyArmPosture.new(-0.1, 0.0384, 0.099355, 0.0)
	@export var right_idle_arm: BodyArmPosture = BodyArmPosture.new(-0.1, 0.0256, 0.141935, 0.0)
	## Only materials that implement the bristle uniform belong here.
	@export var tail_bristle_materials: Array[ShaderMaterial] = []

	## Head: 1 turns toward her left, chin up, and tips toward her left. Her neck takes part of each.
	@export_range(-1.0, 1.0) var head_turn: float = 0.0
	@export_range(-1.0, 1.0) var head_nod: float = 0.0
	@export_range(-1.0, 1.0) var head_tilt: float = 0.0
	## 1 hunches her: shoulders up round her ears and her chest rounded forward, as a frightened cat stands.
	@export_range(0.0, 1.0) var hunch: float = 0.0
	## Her back arched along its length. 1 rounds it forward by ARCH_ROUND_DEGREES in all (on all fours it
	## arches upward, as a frightened cat's does); -1 hollows it by ARCH_HOLLOW_DEGREES.
	@export_range(-1.0, 1.0) var arch: float = 0.0
	## Her back arched sideways along its length: 1 curves it toward her left by ARCH_SIDE_DEGREES in all.
	@export_range(-1.0, 1.0) var arch_side: float = 0.0
	## 1 puts her down on all fours: she kneels, hips tipped forward and low, shins back along the
	## floor, paws on the floor under her shoulders, and her head lifted to look ahead.
	@export_range(0.0, 1.0) var all_fours: float = 0.0
	## A bend at the waist: 1 bends her forward by BEND_FORWARD_DEGREES, -1 back by BEND_BACK_DEGREES
	## (-0.2 is 20 degrees back, as 0.2 is 20 forward; see WAIST_HINGE_DEGREES).
	@export_range(-1.0, 1.0) var lean: float = 0.0
	## A bend at the waist to the side: 1 toward her left by BEND_SIDE_DEGREES, -1 toward her right.
	@export_range(-1.0, 1.0) var lean_side: float = 0.0
	## 1 turns her chest toward her left by TWIST_DEGREES, the turn spread along her back.
	@export_range(-1.0, 1.0) var twist: float = 0.0
	## Blends into a seated posture with the knees forward and the paws below them.
	@export_range(0.0, 1.0) var sit: float = 0.0
	## 1 bends her knees and lowers her hips, feet staying where they are.
	@export_range(0.0, 1.0) var crouch: float = 0.0
	## 1 lifts her whole body off the ground by a full hop.
	@export_range(0.0, 1.0) var hop: float = 0.0
	## Turns her whole body on the spot: 1 is one full turn toward her left.
	@export_range(-1.0, 1.0) var spin: float = 0.0
	## 1 shifts her weight toward her left: hips across, chest leaning back the other way, knees giving.
	@export_range(-1.0, 1.0) var sway: float = 0.0
	## 1 puts her slip-on heels on; 0 is barefoot. In them her paws tip forward and she stands a little taller.
	@export_range(0.0, 1.0) var shoes: float = 0.0:
		set(value):
			shoes = value if not _bound or not _shoe_meshes.is_empty() else 0.0
			for mesh: MeshInstance3D in _shoe_meshes:
				mesh.visible = shoes > 0.0
	## 1 sets her feet apart; 0 is feet together, as she stands.
	@export_range(0.0, 1.0) var stance: float = 0.0

	## Where she stands on the stage, in head radii from its middle as Vector2(x, z) (x toward screen
	## right, z toward the front), and which way she faces: radians about the upright, 0 facing the
	## front and positive toward her left (screen right). Only a walk moves them (MsWaterWalk).
	var place: Vector2 = Vector2.ZERO
	var heading: float = 0.0
	## A temporary look layered over the pose dials, so ending it restores the underlying gaze.
	var learner_look_weight: float = 0.0
	var learner_head: Vector2 = Vector2.ZERO
	var learner_twist: float = 0.0
	## She turns about her hips as they stand at rest, on the floor (see on_floor).
	var floor_pivot: Vector3

	## Idle life, laid over whatever the dials say and never changing them. `breath` runs -1 (out) to 1 (in).
	## `idle_weight` blends her arms into the idle posture (0 not at all, 1 fully) and scales `idle_sway`, her wiggle.
	var breath: float = 0.0
	## How still she holds her breath (0 breathing as `breath` says, 1 her chest held at the middle of a breath): she
	## holds it while she closes her paw on the stick or lays it down (MsWaterPointer), so that grasp is the same at
	## whatever moment of a breath it comes.
	var breath_held: float = 0.0
	var idle_weight: float = 0.0
	var idle_sway: float = 0.0

	## Her parts, made when she is ready: what they all share, then each job.
	var bones: MsWaterBones
	var keep_outs: MsWaterKeepOuts
	var limbs: MsWaterLimbs
	var tail: MsWaterTail
	var clothes: MsWaterClothes
	var cloth_shapes: MsWaterClothShapes
	var walk: MsWaterWalk

	var _bound: bool = false
	var _shoe_meshes: Array[MeshInstance3D] = []
	var _unstepped: float = 0.0
	var _last_spin: float = 0.0
	var _neck: int
	var _head: int
	## Her back's bones, bottom first (SPINE_CHAIN).
	var _back: PackedInt32Array = []
	var _hips: int
	var _left_shoulder: int
	var _right_shoulder: int


	## What a whole-body move puts back when it ends: how high each arm was raised (her left, her
	## right), her tail's shape and how far apart her feet were.
	class Before:
		var arms: Vector2
		var tail_shape: String
		var feet: float


	func _ready() -> void:
		bones = MsWaterBones.new(skeleton, body_layout)
		_neck = bones.find("Neck")
		_head = bones.find("Head")
		for bone: String in SPINE_CHAIN:
			_back.append(bones.find(bone))
		_hips = bones.find("Hips")
		_left_shoulder = bones.find("LeftShoulder")
		_right_shoulder = bones.find("RightShoulder")
		floor_pivot = bones.rest_origin(_hips) * Vector3(1.0, 0.0, 1.0)
		# The head model is built round its own origin; she carries it a little above that, on her neck.
		var head_basis: Basis = Basis.from_scale(Vector3.ONE * body_layout.head_scale)
		head_mount.transform = skeleton.get_bone_global_rest(_head).affine_inverse() * Transform3D(head_basis, bones.head_centre_at_rest())
		if gaze_target == null: gaze_target = head_mount
		if head_geometry != null:
			var to_head: Transform3D = head_mount.global_transform.affine_inverse()
			for node: Node in head_geometry.find_children("*", "MeshInstance3D", true, false):
				var part: MeshInstance3D = node
				var bounds: AABB = to_head * part.global_transform * part.get_aabb()
				head_bounds = head_bounds.merge(bounds) if head_bounds.has_volume() else bounds
		keep_outs = MsWaterKeepOuts.new(bones)
		limbs = MsWaterLimbs.new(self)
		tail = MsWaterTail.new(self)
		clothes = MsWaterClothes.new(self)
		cloth_shapes = MsWaterClothShapes.new(self)
		walk = MsWaterWalk.new(self)
		for part: String in ["Shoes", "ShoesOutline"]:
			var mesh: MeshInstance3D = skeleton.get_node_or_null(part) as MeshInstance3D
			if mesh != null:
				_shoe_meshes.append(mesh)
		_bound = true
		shoes = shoes  # hides or shows them
		pose_now()
		if simulate_cloth:
			cloth_shapes.start()


	func head_corners() -> PackedVector3Array:
		var corners: PackedVector3Array = []
		for index: int in 8: corners.append(head_mount.global_transform * head_bounds.get_endpoint(index))
		return corners


	func seated_hip_drop() -> float:
		return sit * limbs.thigh


	func rest_hip_y() -> float:
		return skeleton.get_bone_rest(_hips).origin.y - seated_hip_drop()


	## A tween for her dials. Everything that moves her bones runs on the physics clock (see _physics_process).
	func dial_tween() -> Tween:
		return create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)


	## Poses her at once from the dials as they are, for a caller that has changed them outside a
	## physics step. During a physics step it does nothing: many dials change in a step, and she is
	## posed from them all at the start of the next.
	func pose_now() -> void:
		if not Engine.is_in_physics_frame():
			_pose()


	## Her body moves on the physics clock, not the drawing clock. The shipped bone-driven rig uses 60 Hz;
	## its secondary chains retain their own 120 Hz accumulator below. Optional simulated cloth is solved
	## once per physics step, against her pose as it is at that step. If her bones moved
	## once per drawn frame instead, the cloth on screen would always belong to the frame before, and in
	## a fast move a sleeve would trail the arm inside it, by more whenever steps and frames slip.
	##
	## Within a step the order is: her bones are posed here from the dials as the last step's tweens
	## left them, the cloth's pins and shapes are put where those bones are, the tweens then move the
	## dials on (which poses nothing yet), and last the cloth is solved. So what is drawn is
	## always one pose and the cloth that was solved for it.
	##
	## The retired cloth simulation needed 240 Hz: at 60 Hz sleeve pins jumped too far during twirls.
	## The optional cloth simulation defaults off; opting back into that simulation also requires its old rate.
	func _physics_process(delta: float) -> void:
		var preview: bool = idle_preview_interval > 0.0 and not simulate_cloth
		if preview:
			_preview_elapsed += delta
			if _preview_elapsed < idle_preview_interval:
				return
			delta = _preview_elapsed
			_preview_elapsed = 0.0
		else:
			_preview_elapsed = 0.0
			_preview_cloth_steps = 0
		_pose()
		keep_outs.place(clothes.sleeves)
		if not cloth_shapes.cloths.is_empty():
			cloth_shapes.place()
			for cloth: MsWaterCloth in cloth_shapes.cloths:
				cloth.carry_pinned()
			cloth_shapes.keep_on(delta)
		tail.clock_seconds += delta
		_unstepped += delta
		# A whole turn brings her back to the same pose, so the speed of the spin is measured the short way round.
		var spin_rate: float = wrapf((spin - _last_spin) * TAU, -PI, PI) / maxf(delta, 1e-4)
		_last_spin = spin
		var flare: float = minf(MsWaterClothes.FLARE_PER_SPIN * spin_rate * spin_rate, MsWaterClothes.FLARE_MOST)
		if not preview:
			clothes.flare(flare)
		var steps: int = 0
		while _unstepped >= CHAIN_STEP_SECONDS:
			_unstepped -= CHAIN_STEP_SECONDS
			tail.step(CHAIN_STEP_SECONDS)
			if not preview:
				_apply_chains(steps > 0)
			steps += 1
		if preview and steps > 0:
			_preview_cloth_steps += steps
			# The clothes still ride their parent bones between contact solves.
			if _preview_cloth_steps >= steps * 2:
				clothes.flare(flare)
				_apply_clothes(false, _preview_cloth_steps)
				_preview_cloth_steps = 0
			tail.apply(false, steps)
		if not cloth_shapes.cloths.is_empty():
			cloth_shapes.place_skirt_panels(clampf((_unstepped + delta) / CHAIN_STEP_SECONDS, 0.0, 1.0))


	func _apply_chains(reuse_contacts: bool) -> void:
		_apply_clothes(reuse_contacts, 1)
		tail.apply(reuse_contacts)
		if not cloth_shapes.cloths.is_empty():
			cloth_shapes.note_skirt_moved()


	func _apply_clothes(reuse_contacts: bool, steps: int) -> void:
		for chain: MsWaterChain in clothes.chains:
			chain.step([], false, reuse_contacts, steps)


	## A jump on the spot: she crouches, pushes off, rises and falls freely with her feet apart and her
	## tail straight out behind her, lands on bent knees with her feet apart, straightens, and skips her
	## feet back to where they were. Each stage hands its speed to the next, so nothing starts or stops dead.
	func jump() -> Tween:
		var before: Before = _start_move()
		var tween: Tween = dial_tween()
		tween.tween_property(self, ^"crouch", 0.9, 0.24).set_trans(Tween.TRANS_SINE)
		# Push off: her legs straighten faster and faster, and her arms start up.
		tween.tween_property(self, ^"crouch", 0.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		limbs.raise_arms(tween, 0.75, 0.75, 0.4, true)
		tween.tween_property(self, ^"hop", 1.0, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(self, ^"stance", 1.0, 0.3).set_trans(Tween.TRANS_SINE)
		tween.tween_property(self, ^"hop", 0.0, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		limbs.raise_arms(tween, 0.3, 0.3, 0.3, true)
		# Landing: her knees take the fall, quickly at first.
		tween.tween_property(self, ^"crouch", 0.75, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(self, ^"crouch", 0.0, 0.36).set_trans(Tween.TRANS_SINE)
		limbs.raise_arms(tween, before.arms.x, before.arms.y, 0.36, true)
		_end_move(tween, before, 0.6)
		return tween


	## One full turn on the spot with a small hop, arms out, feet apart and her tail straight out behind
	## her, toward her left (-1 for her right). She lands with her feet apart and skips them back to where they were.
	## Over the part of the turn in which her flung tail would meet something in the room (MsWaterTail.flung_into)
	## she carries it up instead (_carry_tail): raised over TAIL_RAISE_SECONDS, done MsWaterTail.LIFT_AHEAD of the
	## turn before that part, and let down over TAIL_LOWER_SECONDS from as far after it. If it would meet it near
	## the start of the turn she carries it up from the start, and near the end until the end.
	func twirl(direction: float = 1.0, high_jump: bool = false) -> Tween:
		var lifted: Vector2 = MsWaterTail.flung_into(keep_outs.room.boxes_in(skeleton.global_transform),
				floor_pivot + Vector3(place.x, 0.0, place.y), spin * TAU + heading, direction)
		var lifts: bool = lifted.x >= 0.0
		var raise_at: float = _twirl_seconds(lifted.x - MsWaterTail.LIFT_AHEAD) - TAIL_RAISE_SECONDS if lifts else -1.0
		var lower_at: float = _twirl_seconds(lifted.y + MsWaterTail.LIFT_AHEAD) if lifts and lifted.y + MsWaterTail.LIFT_AHEAD < 1.0 else -1.0
		# The flung shape eases in over START_SHAPE_SECONDS; a raise due sooner is the move's own shape.
		var up_from_start: bool = lifts and raise_at < START_SHAPE_SECONDS
		var before: Before = _start_move(MsWaterTail.LIFTED if up_from_start else "straight_back")
		if up_from_start:
			_aim_tail(true, START_SHAPE_SECONDS)
		if lifts and (not up_from_start or lower_at >= 0.0):
			# On a clock of its own (a step of the move's tween lasts as long as its longest part). The tail comes
			# down only once it is up: a shape's ease is not taken over part way.
			var lifting: Tween = dial_tween()
			var at: float = 0.0
			var up_by: float = START_SHAPE_SECONDS
			if not up_from_start:
				lifting.tween_callback(_carry_tail.bind(true, TAIL_RAISE_SECONDS)).set_delay(raise_at)
				at = raise_at
				up_by = raise_at + TAIL_RAISE_SECONDS
			if lower_at >= 0.0:
				lifting.tween_callback(_carry_tail.bind(false, TAIL_LOWER_SECONDS)).set_delay(maxf(lower_at, up_by) - at)
		var tween: Tween = dial_tween()
		tween.tween_property(self, ^"crouch", 0.45, TWIRL_CROUCH_SECONDS).set_trans(Tween.TRANS_SINE)
		tween.tween_property(self, ^"spin", direction, TWIRL_TURN_SECONDS).set_trans(Tween.TRANS_SINE)
		if not high_jump:
			tween.parallel().tween_property(self, ^"stance", 1.0, 0.3).set_trans(Tween.TRANS_SINE)
		tween.parallel().tween_property(self, ^"crouch", 0.0, 0.2).set_trans(Tween.TRANS_SINE)
		limbs.raise_arms(tween, 0.55, 0.55, 0.4, true)
		var height: float = 0.82 if high_jump else 0.3
		var half_turn: float = TWIRL_TURN_SECONDS * 0.5
		tween.parallel().tween_property(self, ^"hop", height, half_turn).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(self, ^"hop", 0.0, half_turn).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN).set_delay(half_turn)
		# A whole turn is the same pose as none, so the dial can go back to 0 without her moving.
		tween.tween_callback(set.bind(&"spin", 0.0))
		limbs.raise_arms(tween, before.arms.x, before.arms.y, 0.4, false)
		if lifts and lower_at < 0.0:
			# Still up at the end of the turn: it keeps its shape until the move puts back hers, and its root turns back.
			tween.parallel().tween_property(tail, ^"aim_pulse", 0.0, 0.4).set_trans(Tween.TRANS_SINE)
		if high_jump:
			# Bend into the landing and straighten without the small foot-reset hop of a twirl.
			tween.parallel().tween_property(self, ^"crouch", 0.55, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tween.tween_property(self, ^"crouch", 0.0, 0.38).set_trans(Tween.TRANS_SINE)
			tween.tween_callback(tail.set_shape.bind(before.tail_shape, 0.5))
			tween.tween_interval(0.7)
		else:
			_end_move(tween, before, 0.7)
		return tween


	## When, from the start of a twirl, she has turned `share` (0 to 1) of the way round: the turn is eased in and out.
	func _twirl_seconds(share: float) -> float:
		return TWIRL_CROUCH_SECONDS + TWIRL_TURN_SECONDS * acos(1.0 - 2.0 * clampf(share, 0.0, 1.0)) / PI


	## Carries her tail up in a twirl (MsWaterTail.LIFTED, its root turned MsWaterTail.LIFT_AIM) or lets it down
	## (flung straight back again), over `seconds`.
	func _carry_tail(up: bool, seconds: float) -> void:
		tail.set_shape(MsWaterTail.LIFTED if up else "straight_back", seconds)
		_aim_tail(up, seconds)


	func _aim_tail(up: bool, seconds: float) -> void:
		dial_tween().tween_property(tail, ^"aim_pulse", MsWaterTail.LIFT_AIM if up else 0.0, seconds).set_trans(Tween.TRANS_SINE)


	## Walks her to a place on the stage (Vector2(x, z), see `place`) at a pace, ending facing `face`
	## (see MsWaterWalk). Returns the tween to await.
	func walk_to(to: Vector2, face: String, pace: String) -> Tween:
		return walk.start(to, face, pace)


	## Walks her to a place on the stage ending with a heading (radians, see `heading`). Returns the tween to await.
	func walk_facing(to: Vector2, ending_heading: float, pace: String) -> Tween:
		return walk.start_facing(to, ending_heading, pace)


	## Which way her whole body is turned: her heading on the stage and any spin on the spot.
	func facing() -> Basis:
		return Basis(Vector3.UP, spin * TAU + heading)


	## Which way she is turned on the stage, without any spin on the spot.
	func turned() -> Basis:
		return Basis(Vector3.UP, heading)


	## A point in her own space, measured from where she stands and turned with her about her hips, in
	## the skeleton's space. This is the one definition of her own frame; her walk uses it too.
	func on_floor(point: Vector3) -> Vector3:
		return floor_pivot + Vector3(place.x, 0.0, place.y) + turned() * (point - floor_pivot)


	## Her own frame (see on_floor) as a transform into the skeleton's space.
	func own_frame() -> Transform3D:
		var turn: Basis = turned()
		return Transform3D(turn, floor_pivot + Vector3(place.x, 0.0, place.y) - turn * floor_pivot)


	## The other way: a point in the skeleton's space, in her own space.
	func from_floor(point: Vector3) -> Vector3:
		return Basis(Vector3.UP, -heading) * (point - floor_pivot - Vector3(place.x, 0.0, place.y)) + floor_pivot


	## Begins a whole-body move: notes what it will put back, and sends her tail straight out behind her
	## (or into `tail_shape`).
	func _start_move(tail_shape: String = "straight_back") -> Before:
		var before: Before = Before.new()
		before.arms = Vector2(limbs.left.raise, limbs.right.raise)
		before.tail_shape = tail.shape
		before.feet = stance
		tail.set_shape(tail_shape, START_SHAPE_SECONDS)
		return before


	## Ends a whole-body move on its tween: a small skip in which both feet leave the ground just long
	## enough to come back to the stance she had, her tail back in its shape, and `settle_seconds` for
	## her clothes to swing out and settle.
	func _end_move(tween: Tween, before: Before, settle_seconds: float) -> void:
		tween.tween_property(self, ^"hop", 0.12, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(self, ^"stance", before.feet, 0.22).set_trans(Tween.TRANS_SINE)
		tween.tween_property(self, ^"hop", 0.0, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(tail.set_shape.bind(before.tail_shape, 0.5))
		tween.tween_interval(settle_seconds)


	## The turns her back's own dials give one joint of her back (0 the bottom, see SPINE_CHAIN), about
	## model-space axes as they lie at rest: forward or back, twist, sideways. A turn of 1 on a dial is the
	## whole of its range, shared out along her back.
	func back_turns(joint: int) -> Array[Turn]:
		return _back_turns_bent(joint, lean_degrees())


	## Her bend at the waist in degrees, forward positive (see WAIST_HINGE_DEGREES for the back side).
	func lean_degrees() -> float:
		var old_limit: float = WAIST_HINGE_DEGREES / BEND_FORWARD_DEGREES
		if lean >= -old_limit:
			return lean * BEND_FORWARD_DEGREES
		return -WAIST_HINGE_DEGREES - (-lean - old_limit) / (1.0 - old_limit) * (BEND_BACK_DEGREES - WAIST_HINGE_DEGREES)


	## back_turns as they would be with the bend at the waist `bend` degrees (forward positive) and every other dial as it is.
	func _back_turns_bent(joint: int, bend: float) -> Array[Turn]:
		var hinge: float = clampf(bend, -WAIST_HINGE_DEGREES, WAIST_HINGE_DEGREES) * bones.layout.waist_hinge
		var forward: float = BEND_SHARES[joint] * (bend - hinge) + (hinge if joint == WAIST_JOINT else 0.0)
		forward += ARCH_SHARE * arch * (ARCH_ROUND_DEGREES if arch > 0.0 else ARCH_HOLLOW_DEGREES)
		# A turn about her front tips her toward her right, so toward her left is the other way.
		var sideways: float = -(SIDE_SHARES[joint] * lean_side * BEND_SIDE_DEGREES + ARCH_SHARE * arch_side * ARCH_SIDE_DEGREES)
		var twisted: float = clampf(twist * TWIST_DEGREES + learner_twist * learner_look_weight, -TWIST_DEGREES, TWIST_DEGREES)
		var twist_hinge: float = clampf(twisted, -TWIST_HINGE_DEGREES, TWIST_HINGE_DEGREES) * bones.layout.waist_hinge
		var twist_here: float = ARCH_SHARE * (twisted - twist_hinge) + (twist_hinge if joint == WAIST_JOINT else 0.0)
		return [Turn.new(Vector3.RIGHT, forward), Turn.new(Vector3.UP, twist_here), Turn.new(FRONT, sideways)]


	## How much of a bend forward at the waist an arm hanging at rest leaves out, in degrees: none up to
	## WAIST_HINGE_DEGREES, where her arms have always leaned with her chest and every gesture was made;
	## then more and more, until from ARM_PLUMB_DEGREES on the whole bend is left out and the arm hangs as
	## it does when she stands. The curve between is smooth at both ends (a cubic), so an arm eases from
	## her chest's lean to plumb and never jerks; at 40 degrees it leaves out 25, at 50 about 45.
	func arm_unleaned_degrees(bend: float) -> float:
		if bend <= WAIST_HINGE_DEGREES:
			return 0.0
		if bend >= ARM_PLUMB_DEGREES:
			return bend
		var span: float = ARM_PLUMB_DEGREES - WAIST_HINGE_DEGREES
		var t: float = (bend - WAIST_HINGE_DEGREES) / span
		# Hermite: from 0 with no slope at the hinge to the whole bend, rising as fast as the bend, at the plumb end.
		return ARM_PLUMB_DEGREES * (3.0 * t * t - 2.0 * t * t * t) + span * (t * t * t - t * t)


	## The turn an arm is given first (BodyArm.unbent) so it hangs as a relaxed arm hangs: it takes her
	## chest from where her back's dials put it to where it would be if her back were bent forward less
	## (arm_unleaned_degrees) and less to the side; about model-space axes. A bend back, an arch and a
	## twist it leaves alone: there her arms stay with her chest.
	func hung_arm(arm: BodyArm) -> Quaternion:
		var bend: float = lean_degrees()
		var unleaned: float = arm_unleaned_degrees(bend)
		if unleaned == 0.0 and lean_side == 0.0 and arch_side == 0.0:
			return Quaternion.IDENTITY
		# Across a sideways bend the arm on the inside hangs plumb, clear of her hip. The arm on the outside
		# keeps part of the bend: hanging plumb from a shoulder lifted over her middle it would fall
		# through her, and carried wholly with her chest it would stick out like a wing. Near upright the
		# two blend, so an arm never jumps as the bend changes side.
		var toward_left: float = lean_side * BEND_SIDE_DEGREES + arch_side * ARCH_SIDE_DEGREES
		var inside: float = smoothstep(-ARM_SIDE_BLEND_DEGREES, ARM_SIDE_BLEND_DEGREES, toward_left * arm.side.mirror)
		var sideways_kept: float = lerpf(OUTSIDE_ARM_KEEPS, 0.0, inside)
		var bent: Quaternion = Quaternion.IDENTITY
		var hung: Quaternion = Quaternion.IDENTITY
		for joint: int in _back.size():
			bent *= MsWaterBones.turned(back_turns(joint)).get_rotation_quaternion()
			var turns: Array[Turn] = _back_turns_bent(joint, bend - unleaned)
			turns[2].degrees *= sideways_kept
			hung *= MsWaterBones.turned(turns).get_rotation_quaternion()
		return bent.inverse() * hung


	## Poses her bones from the dials.
	func _pose() -> void:
		if not _bound:
			return
		# A walk says where she is now, and swings her arms and tail.
		walk.carry()
		# Her arms and hands are the dials' pose, blended toward the idle posture by idle_weight, from where
		# each arm hangs (hung_arm): carried with her chest, a deep bow would swing them out behind her and a
		# sideways bend would swing one in through her hip.
		for arm: BodyArm in limbs.arms:
			arm.unbent = hung_arm(arm)
		limbs.pose_arms(idle_weight)
		var swayed: float = clampf(sway + idle_sway * idle_weight, -1.0, 1.0)
		var turn: float = lerpf(head_turn, learner_head.x, learner_look_weight)
		var nod: float = lerpf(head_nod, learner_head.y, learner_look_weight)
		var tilt: float = head_tilt * (1.0 - learner_look_weight)
		# Her neck bends for part of every head movement; her head finishes it, turning at the base of her skull.
		nod = bones.layout.nodded(nod)
		for bone: int in [_neck, _head]:
			var share: float = bones.layout.neck_share if bone == _neck else 1.0 - bones.layout.neck_share
			bones.turn(bone, [
				Turn.new(Vector3.UP, turn * HEAD_TURN_DEGREES * share),
				# Her head stays level as her chest tips with each breath and leans with a sway.
				Turn.new(Vector3.RIGHT, (-nod * HEAD_NOD_DEGREES + _breathing() * BREATH_TIP_DEGREES - all_fours * ALL_FOURS_HEAD_DEGREES) * share),
				Turn.new(FRONT, (-tilt * HEAD_TILT_DEGREES - swayed * SWAY_LEAN_DEGREES * 0.6) * share),
			])
		# Breathing: her chest rises and tips back a little below her ribs, and her shoulders lift.
		var ribs: int = _back[RIBS_JOINT]
		skeleton.set_bone_pose_position(ribs, skeleton.get_bone_rest(ribs).origin + Vector3(0.0, _breathing() * BREATH_RISE, 0.0))
		var shoulders: float = _breathing() * BREATH_SHOULDER_DEGREES + hunch * HUNCH_SHOULDER_DEGREES
		bones.turn(_left_shoulder, [Turn.new(FRONT, shoulders)])
		bones.turn(_right_shoulder, [Turn.new(FRONT, -shoulders)])
		# Her back: every joint takes its share of her back's dials; a sway leans it at her waist, and a
		# breath and a hunch tip it below her ribs. Each joint is bent forward or back first, then
		# twisted, then bent sideways, so a twist and a sideways bend are about her back as it is bent.
		var bends: Array[Transform3D] = []
		var bent: Transform3D = Transform3D.IDENTITY
		for joint: int in _back.size():
			var turns: Array[Turn] = back_turns(joint)
			var own: Basis = MsWaterBones.turned(turns)
			var pivot: Vector3 = bones.rest_origin(_back[joint])
			bent = bent * Transform3D(own, pivot - own * pivot)
			bends.append(bent)
			if joint == WAIST_JOINT:
				turns[2].degrees += swayed * SWAY_LEAN_DEGREES
			elif joint == RIBS_JOINT:
				turns[0].degrees += -_breathing() * BREATH_TIP_DEGREES + hunch * HUNCH_CHEST_DEGREES
			bones.turn(_back[joint], turns)
		keep_outs.back_bends = bends
		# Her hips carry everything: up for a hop, down for a crouch, round for a spin, across for a sway.
		var legs_long: float = limbs.thigh + limbs.shin
		var shift: float = swayed * body_layout.sway_shift + walk.shift
		# With her feet apart each foot stands out to its own side by this much.
		var apart: float = legs_long * sin(deg_to_rad(stance * STANCE_DEGREES))
		# Shifting across, or standing with her feet apart, lowers her hips by just enough that the leg
		# that has furthest to reach is straight and both feet stay flat where they are.
		var furthest: float = apart + absf(shift)
		var drop: float = crouch * body_layout.crouch_drop + legs_long - sqrt(legs_long * legs_long - furthest * furthest) + walk.drop
		var spun: Basis = facing()
		skeleton.set_bone_pose_position(_hips, skeleton.get_bone_rest(_hips).origin
			+ Vector3(place.x, hop * body_layout.hop_height - drop - seated_hip_drop() - all_fours * body_layout.all_fours_drop + shoes * HEEL_RISE * (1.0 - all_fours), place.y)
			+ spun * Vector3(shift, 0.0, -all_fours * body_layout.all_fours_back))
		bones.turn(_hips, [Turn.new(Vector3.UP, spin * 360.0 + rad_to_deg(heading)), Turn.new(Vector3.RIGHT, all_fours * ALL_FOURS_PITCH_DEGREES)])
		limbs.pose_legs(apart, shift, drop)
		if sit > 0.0:
			limbs.seat_legs(spun, sit)
		# Walking, each paw is then put where the walk has it.
		walk.place_feet()
		# Last, with her hips, chest and head where they will be: feet and paws set down for all fours,
		# and paws that have been sent to her face; then an arm that holds her pointer.
		if all_fours > 0.0:
			limbs.plant(spun, apart, all_fours)
		limbs.reach_faces()
		limbs.hold(idle_weight)
		posed.emit()


	## Her breath as it moves her now (`breath`, held still by `breath_held`).
	func _breathing() -> float:
		return breath * (1.0 - breath_held)


class MsWaterLimbs extends RefCounted:
	## Her arms and legs, a part of MsWaterBody: one BodyArm and one BodyLeg for each side, and what is
	## done to both of a pair. Her own left comes first in each.

	var left: BodyArm
	var right: BodyArm
	var arms: Array[BodyArm] = []
	var legs: Array[BodyLeg] = []
	## The lengths of her thigh and shin as built, which also say how far her hips can come down.
	var thigh: float
	var shin: float

	var _body: MsWaterBody


	func _init(body: MsWaterBody) -> void:
		_body = body
		var bones: MsWaterBones = body.bones
		left = BodyArm.new(BodySide.left(), bones, body.left_idle_arm)
		right = BodyArm.new(BodySide.right(), bones, body.right_idle_arm)
		arms = [left, right]
		thigh = bones.length_between(bones.find("LeftUpperLeg"), bones.find("LeftLowerLeg"))
		shin = bones.length_between(bones.find("LeftLowerLeg"), bones.find("LeftFoot"))
		for side: BodySide in BodySide.both():
			legs.append(BodyLeg.new(side, bones, thigh, shin))


	func arm(side: BodySide) -> BodyArm:
		return left if side == BodySide.left() else right


	## Sends a paw to a place on her face, one of FaceLayout.FACE_PLACES, and holds it there: the place
	## moves with her head and the paw goes with it, resting on the surface. Returns the tween to await.
	func reach_paw(side: BodySide, place: String, seconds: float = 0.4) -> Tween:
		assert(BodyArm.FaceLayout.FACE_PLACES.has(place), "unknown place on her face: " + place)
		arm(side).reach_place = place
		var tween: Tween = _body.dial_tween().set_trans(Tween.TRANS_SINE)
		tween.tween_property(arm(side), ^"reach_weight", 1.0, maxf(seconds, 0.01))
		return tween


	## Lets a paw go back to where her arm's dials put it.
	func release_paw(side: BodySide, seconds: float = 0.4) -> Tween:
		var tween: Tween = _body.dial_tween().set_trans(Tween.TRANS_SINE)
		tween.tween_property(arm(side), ^"reach_weight", 0.0, maxf(seconds, 0.01))
		tween.tween_callback(func() -> void: arm(side).reach_place = "")
		return tween


	## Eases both arms' raise dials on a tween, the left arm's first; `alongside` starts them with the
	## tween's last step and not after it.
	func raise_arms(tween: Tween, left_raise: float, right_raise: float, seconds: float, alongside: bool) -> void:
		(tween.parallel() if alongside else tween).tween_property(left, ^"raise", left_raise, seconds).set_trans(Tween.TRANS_SINE)
		tween.parallel().tween_property(right, ^"raise", right_raise, seconds).set_trans(Tween.TRANS_SINE)


	## Poses her arms and hands: the dials' pose, blended toward the idle posture by `idle`.
	func pose_arms(idle: float) -> void:
		for each: BodyArm in arms:
			each.pose(idle)


	## Stands her legs under her hips, which MsWaterBody has just placed (see BodyLeg.stand).
	func pose_legs(apart: float, shift: float, drop: float) -> void:
		for leg: BodyLeg in legs:
			leg.stand(apart, shift, drop, _body.crouch, _body.hop, _body.shoes)


	## Makes her legs hang from the front of the seat.
	func seat_legs(spun: Basis, weight: float) -> void:
		for leg: BodyLeg in legs:
			leg.sit(spun, weight)


	## Sets her feet and paws down for all fours, with her hips and chest where they will be.
	func plant(spun: Basis, apart: float, weight: float) -> void:
		for i: int in arms.size():
			legs[i].kneel(spun, apart, weight)
			arms[i].plant(spun, weight)


	## Holds each paw at the place on her face it has been sent to, with her head where it will be.
	func reach_faces() -> void:
		var turned: Basis = _body.turned()
		for each: BodyArm in arms:
			each.reach_face(turned)


	## Bends each arm that holds something (BodyArm.hold), last of all.
	func hold(idle: float) -> void:
		var her: Transform3D = _body.own_frame()
		for each: BodyArm in arms:
			each.hold(her, idle)


class MsWaterWalk extends RefCounted:
	## Her walk, a part of MsWaterBody: where she may walk, her paces, and how a Gait's plan is laid on her
	## bones. The gait plans the steps and knows nothing about her; her numbers are here.
	##
	## Places are in head radii from the middle of the stage, x toward screen right and z toward the front,
	## as Vector2(x, z). Headings are radians about the upright: 0 faces the front, positive turns toward
	## her left (screen right).

	const Footing := Gait.Footing

	## The stage she may walk on, chosen so that the whole of her stays in the puppet stage's body view.
	const STAGE_X: Vector2 = Vector2(-2.5, 2.5)
	const STAGE_Z: Vector2 = Vector2(-3.0, 1.5)
	## The room she takes up standing: to each side, and in front of and behind her (skirt and tail).
	const ROOM: Vector2 = Vector2(1.3, 1.4)
	## Named places on the stage.
	const PLACES: Dictionary[String, Vector2] = {
		"centre": Vector2(0.0, 0.0), "left": Vector2(-2.2, 0.0), "right": Vector2(2.2, 0.0), "front": Vector2(0.0, 1.3), "back": Vector2(0.0, -2.6),
		"front_left": Vector2(-2.2, 1.3), "front_right": Vector2(2.2, 1.3), "back_left": Vector2(-2.2, -2.6), "back_right": Vector2(2.2, -2.6),
	}
	## Which way she ends facing: a heading, or "travel" for the way she walked.
	const FACINGS: Dictionary[String, float] = {"front": 0.0, "left": -PI * 0.5, "right": PI * 0.5, "back": PI}
	const FACE_OPTIONS: PackedStringArray = ["front", "left", "right", "back", "travel"]
	## Her paces: how far one foot travels in a step at most, and how long a step takes.
	const PACES: Dictionary[String, Vector2] = {"stroll": Vector2(1.375, 0.62), "walk": Vector2(1.875, 0.52), "brisk": Vector2(2.25, 0.44)}
	## Her feet stand almost touching; walking, each is put down this much further out, so a swinging paw
	## does not brush the other leg.
	const WIDEN: float = 0.14
	## How high a full step lifts her paw, and how far her toes point down at the top of it.
	const LIFT: float = 0.32
	const TOE_DEGREES: float = 22.0
	## Pointing the toes down brings them nearer the floor than the ankle is lifted; at most this share of the lift.
	const TOE_CLEAR: float = 0.6
	## How far her hips sway over the foot she stands on, her arms swing (an arm dial's worth, per full
	## step), and her tail swings the other way.
	const HIP_SWAY: float = 0.07
	const ARM_SWING: float = 0.7
	## An arm this far from hanging at any joint, in degrees (or a reach to her face this strong), holds it
	## still: raised, swung forward, swung back, the elbow bent, the upper arm rolled.
	const FREE_DEGREES: PackedFloat64Array = [10.0, 8.0, 7.0, 11.0, 9.0]
	const FREE_REACH: float = 0.1
	## The most her body moves sideways in one step of a short move, and how much lower her hips are at
	## each landing than halfway through a step.
	const SIDE_STEP: float = 0.3
	const BOB: float = 0.03
	const TAIL_SWAY: float = 0.15

	## Emitted when a walk is over (with its tween's `finished`, or after a halt, with the tween that replaced it).
	signal ended

	## How far the walk has gone, in seconds; a tween on the physics clock moves it.
	var time: float = 0.0
	## Lowered and shifted across her own hips by the walk at this moment; 0 when she is not walking.
	var drop: float = 0.0
	var shift: float = 0.0

	var _body: MsWaterBody
	var _gait: Gait = null
	var _now: Gait.Sample = null
	## How high each ankle stands off the floor, as it stood when the walk began (heels make it higher).
	var _ankle_heights: PackedFloat32Array = [0.0, 0.0]
	## Where this walk ends, and facing which way.
	var _target: Vector2 = Vector2.ZERO
	var _final_heading: float = 0.0
	## How far one foot travels in a full step at this walk's pace; a full step swings her arms fully.
	var _stride_length: float = 1.0
	## The tween that moves this walk's time, and when a halt asked for takes effect (a footfall, in walk
	## seconds; -1 when none is asked for).
	var _tween: Tween = null
	var _halt_at: float = -1.0
	## How far her paw reaches past her ankle, as built.
	var _foot_length: float


	func _init(body: MsWaterBody) -> void:
		_body = body
		var bones: MsWaterBones = body.bones
		var toe: int = bones.skeleton.find_bone("LeftFootTip")
		_foot_length = bones.length_between(bones.find("LeftFoot"), toe) if toe >= 0 else bones.layout.bone_lengths["LeftFoot"]


	## True while a walk is under way.
	func walking() -> bool:
		return _gait != null


	## Is a point on the stage? Takes Vector2(x, z).
	static func on_stage(point: Vector2) -> bool:
		return point.x >= STAGE_X.x and point.x <= STAGE_X.y and point.y >= STAGE_Z.x and point.y <= STAGE_Z.y


	## Can she stand at a point, Vector2(x, z), without being in something that stands on the stage (`thing`
	## is its box in the room)? She needs ROOM.x to each side of her for her skirt, and ROOM.y in front of
	## and behind her for her skirt and tail. Only where she ends is asked, not the way there.
	static func clear_of(point: Vector2, thing: AABB) -> bool:
		return (point.x + ROOM.x <= thing.position.x or point.x - ROOM.x >= thing.end.x
				or point.y + ROOM.y <= thing.position.z or point.y - ROOM.y >= thing.end.z)


	## Her heading at the end of a walk to `place` with `face` (one of FACE_OPTIONS).
	func heading_for(place: Vector2, face: String) -> float:
		if face != "travel":
			return FACINGS[face]
		var travel: Vector2 = place - _body.place
		return _body.heading if travel.length() < 1e-3 else atan2(travel.x, travel.y)


	## Walks her to `place` at a pace (one of PACES), ending facing `face`. Returns the tween to await.
	## Her feet start from where they stand and end at the same spacing.
	func start(place: Vector2, face: String, pace: String) -> Tween:
		return start_facing(place, heading_for(place, face), pace)


	## Walks her to `place` at a pace, ending with heading `ending_heading` (radians). Returns the tween to await.
	func start_facing(place: Vector2, ending_heading: float, pace: String) -> Tween:
		var size: float = _body.body_layout.stride
		return start_stride(place, ending_heading, PACES[pace] * Vector2(size, sqrt(size)), LIFT * size)


	## Hip calibration is given in leg-length fractions: mid-stance drop and additional drop at contact.
	func start_stride(place: Vector2, ending_heading: float, paced: Vector2, lift: float,
			curve_offset: float = 0.0, hip_drop: Vector2 = Vector2.ZERO) -> Tween:
		_final_heading = ending_heading
		_target = place
		var feet: Array[Footing] = []
		for i: int in _body.limbs.legs.size():
			var ankle: Vector3 = _body.limbs.legs[i].ankle()
			_ankle_heights[i] = ankle.y
			feet.append(Footing.new(Vector2(ankle.x, ankle.z), _body.heading))
		_halt_at = -1.0
		_stride_length = paced.x
		var leg: float = _body.limbs.thigh + _body.limbs.shin
		var stride: Gait.Stride = Gait.Stride.new(paced.x, paced.y, lift, leg, SIDE_STEP, BOB)
		if hip_drop.y > 0.0:
			stride.mid_drop = leg * hip_drop.x
			stride.bob = leg * hip_drop.y
		stride.widen = WIDEN
		stride.curve_offset = curve_offset
		# The gait's body is where she turns: her hips (MsWaterBody.on_floor).
		var pivot: Vector2 = Vector2(_body.floor_pivot.x, _body.floor_pivot.z)
		var body_at: Footing = Footing.new(pivot + _body.place, _body.heading)
		_gait = Gait.plan(body_at, feet, pivot + place, _final_heading, stride)
		time = 0.0
		var tween: Tween = _body.dial_tween()
		tween.tween_property(self, ^"time", _gait.seconds(), maxf(_gait.seconds(), 0.01))
		tween.tween_callback(_finish)
		_tween = tween
		return tween


	func cancel() -> void:
		if not walking(): return
		_tween.kill()
		_target = _body.place
		_final_heading = _body.heading
		_finish()


	## Ends the walk under way early: at the next footfall she stops going where she was going and brings
	## her feet together where that step landed (Gait.close_after: a step or two), ending facing as she faced
	## then. A walk with no more than its closing steps left goes on to its end. The walk's tween is replaced,
	## so a caller that halts waits on walking(), not on the tween. Nothing happens when she is not walking.
	func halt() -> void:
		if _gait == null or _halt_at >= 0.0:
			return
		_halt_step = _gait.step_at(time)
		# The last two steps are the arrival and the one that brings her feet together.
		if _halt_step >= _gait.step_count() - 2:
			return
		_halt_at = _gait.footfall(_halt_step)


	## The step whose landing a halt waits for.
	var _halt_step: int = 0


	## At the footfall a halt waits for (within a frame after it, before the next foot lifts): the rest of the
	## walk becomes its closing steps, and the tween runs on from here to the new end.
	func _halt_now() -> void:
		_halt_at = -1.0
		_gait.close_after(_halt_step)
		var pivot: Vector2 = Vector2(_body.floor_pivot.x, _body.floor_pivot.z)
		var pose: Gait.Footing = _gait.sample(_gait.seconds()).body
		_target = pose.place - pivot
		_final_heading = pose.heading
		_tween.kill()
		var tween: Tween = _body.dial_tween()
		tween.tween_property(self, ^"time", _gait.seconds(), maxf(_gait.seconds() - time, 0.01))
		tween.tween_callback(_finish)
		_tween = tween


	## At the start of her pose: where the walk has her now, how her arms swing and her tail sways.
	func carry() -> void:
		if _gait == null:
			return
		if _halt_at >= 0.0 and time >= _halt_at:
			_halt_now()
		_now = _gait.sample(time)
		_body.place = _now.body.place - Vector2(_body.floor_pivot.x, _body.floor_pivot.z)
		_body.heading = _now.body.heading
		drop = _now.drop
		shift = _now.sway * HIP_SWAY * _now.weight
		_body.tail.walk_sway = -_now.sway * TAIL_SWAY * _now.weight
		# The arm on the side of the foot that is behind swings forward.
		var ahead: float = (_now.body.local(_now.feet[0].place).y - _now.body.local(_now.feet[1].place).y) / _stride_length
		for i: int in _body.limbs.arms.size():
			var side: float = -1.0 if i == 0 else 1.0
			_body.limbs.arms[i].swing = side * ahead * ARM_SWING * _now.weight * _hanging_free(_body.limbs.arms[i])


	## With her hips placed and her legs stood under them: each leg bent to put its paw where the walk has it.
	func place_feet() -> void:
		if _gait == null:
			return
		for i: int in _body.limbs.legs.size():
			var foot: Footing = _now.feet[i]
			var ankle: Vector3 = Vector3(foot.place.x, _ankle_heights[i] + _now.lift[i], foot.place.y)
			# Her toes point down only as far as the lift keeps them off the floor: a small step lifts the paw only a little.
			var toes: float = minf(_now.swing[i] * TOE_DEGREES, rad_to_deg(asin(clampf(TOE_CLEAR * _now.lift[i] / _foot_length, 0.0, 1.0))))
			_body.limbs.legs[i].walk_to(ankle, Basis(Vector3.UP, foot.heading), toes, _body.shoes, _now.weight)


	## How freely an arm hangs, 1 to 0: an arm held in a pose, sent to her face or holding something does not swing. Its
	## swing fades out over the first few degrees any joint is turned (FREE_DEGREES), so posing it
	## mid-walk does not snap.
	static func _hanging_free(arm: BodyArm) -> float:
		var turned: PackedFloat64Array = [
			absf(arm.raise) * BodyArm.RAISE_DEGREES, maxf(arm.forward, 0.0) * BodyArm.FORWARD_DEGREES, maxf(-arm.forward, 0.0) * BodyArm.BACK_DEGREES,
			absf(arm.bend) * BodyArm.BEND_DEGREES, absf(arm.twist) * BodyArm.TWIST_DEGREES,
		]
		var held: float = maxf(arm.reach_weight, arm.hold_weight) / FREE_REACH
		for joint: int in turned.size():
			held = maxf(held, turned[joint] / FREE_DEGREES[joint])
		return 1.0 - smoothstep(0.0, 1.0, held)


	## The walk is over: she stands where it put her, and what it borrowed is back at rest.
	func _finish() -> void:
		_body.place = _target
		_body.heading = wrapf(_final_heading, -PI, PI)
		_gait = null
		_now = null
		drop = 0.0
		shift = 0.0
		_body.tail.walk_sway = 0.0
		for arm: BodyArm in _body.limbs.arms:
			arm.swing = 0.0
		ended.emit()


class MsWaterTail extends RefCounted:
	## Her tail, a part of MsWaterBody.
	##
	## The tail has a resting shape (one of SHAPES) and, on top of it, motion
	## that travels as a wave: the base follows what was asked, each bone chases the
	## one before it through a damped spring, and the swing grows toward the tip.
	## Its tip can also be sent to a place, bending the tail round her body to get there.
	##
	## Every dial runs -1 to 1 unless it says otherwise, and holds until changed. Left and right here
	## are HER left and right (her left is model +X); the puppet's channel table renames them to screen sides.

	const Capsule := MsWaterKeepOuts.Capsule

	const SHAPES: PackedStringArray = ["up", "question", "straight_back", "low", "tucked", "arched"]
	## Places the tail tip can be sent. Left and right are HER left and right here; the puppet renames them to screen sides.
	const PLACES: PackedStringArray = ["her_left_paw", "her_right_paw", "floor_her_left", "floor_her_right", "front", "behind_head"]
	## How far the tail keeps its centre line from the robe and the floor.
	const RADIUS: float = 0.38
	## The tail roots inside the robe, so its first joints are allowed to be there.
	const FREE_JOINTS: int = 2
	## Degrees the tip-most bone turns for a coil of 1; bones nearer the root turn less.
	const COIL_DEGREES: float = 34.0
	## How far its centre line keeps from the things in the room (MsWaterKeepOuts.room): its widest radius (0.35) plus the outline width.
	const OFF_ROOM: float = 0.42
	## The very tip may come this much closer than the rest of the tail, so it can still touch a paw.
	const TIP_CLOSER: float = 0.45
	## In a whole-body move her tail is held "straight_back", and in a twirl it sweeps round with her: measured
	## in the dance with no board, its tip FLUNG_OUT from where she stands, and every point of it more than 1.5
	## out between heights (skeleton space) -2.87 and -0.78, within FLUNG_HEIGHTS. Over the part of a twirl in
	## which it would come within OFF_ROOM and FLUNG_SPARE of a thing in the room (flung_into), she carries it
	## LIFTED instead, raised by LIFT_AHEAD of the turn before that part and let down as far after it
	## (MsWaterBody.twirl). LIFTED leans to her right, where her raised arm is, and turning to her right the
	## tail trails into it: carried up, its root is also turned LIFT_AIM toward her left (an aim_pulse), which
	## keeps it 0.5 clear of her arms (measured at the dance's twirl spot; 0.0, touching, without).
	const FLUNG_OUT: float = 4.48
	const FLUNG_HEIGHTS: Vector2 = Vector2(-3.3, -0.35)
	const FLUNG_SPARE: float = 0.05
	const LIFTED: String = "up"
	const LIFT_AHEAD: float = 25.0 / 360.0
	const LIFT_AIM: float = 0.3
	## Directions of the turn tried by flung_into, and how far apart points along each are tried.
	const TURN_SAMPLES: int = 144
	const ALONG_STEP: float = 0.2

	## Degrees each tail bone turns for a swing or lift of 1, before the envelope along the tail.
	## Ten bones at 11 degrees carry the tip about 110 degrees round at full swing.
	const SWING_DEGREES: float = 11.0
	const LIFT_DEGREES: float = 4.0
	## Degrees the whole tail turns at its root for an aim of 1: straight out to the side.
	const AIM_DEGREES: float = 90.0
	## Each tail bone chases the one before it like a damped spring: stiffer is snappier, less damping
	## overshoots more. Loose enough that the tip trails the base by most of a second, which is what
	## makes a wag travel along the tail as a wave.
	const STIFFNESS: float = 140.0
	const DAMPING: float = 14.0
	## How much of the way to its wanted pose the tail moves each step.
	const FOLLOW: float = 0.3

	## Passing movements of the tail, by name. Each is a list of steps played one after another; a step
	## is how long it takes and the passing dials (pulse, aim_pulse, tip_pulse, quiver) it eases to new
	## values together, or no dials at all for a wait. "smooth" eases each step in and out.
	const GESTURES: Dictionary[String, Dictionary] = {
		# One quick flick from the base; the wave runs down to the tip. The wait lets it get there and settle.
		"flick": {"smooth": false, "steps": [[0.09, {&"pulse": 1.0}], [0.12, {&"pulse": -0.55}], [0.16, {&"pulse": 0.0}], [0.5, {}]]},
		# Two sweeps of the tail from side to side.
		"swish": {"smooth": true, "steps": [
			[0.38, {&"pulse": 0.8}], [0.38, {&"pulse": -0.8}], [0.38, {&"pulse": 0.8}], [0.38, {&"pulse": -0.8}], [0.38, {&"pulse": 0.0}], [0.4, {}],
		]},
		# Three large, slow sweeps.
		"wag": {"smooth": true, "steps": [
			[1.3, {&"pulse": 1.0}], [1.3, {&"pulse": -1.0}], [1.3, {&"pulse": 1.0}], [1.3, {&"pulse": -1.0}], [1.3, {&"pulse": 1.0}], [1.3, {&"pulse": -1.0}],
			[1.3, {&"pulse": 0.0}], [0.4, {}],
		]},
		# A very large wag: the root swings the whole tail far out to each side while a wave runs down its length, then runs out.
		"wave": {"smooth": true, "steps": [
			[0.95, {&"aim_pulse": 0.55, &"pulse": 1.0}], [0.95, {&"aim_pulse": -0.55, &"pulse": -1.0}], [0.95, {&"aim_pulse": 0.55, &"pulse": 1.0}],
			[0.95, {&"aim_pulse": -0.55, &"pulse": -1.0}], [0.95, {&"aim_pulse": 0.0, &"pulse": 0.0}], [0.9, {}],
		]},
		# The last third of the tail curls one way and back, twice: the small twitch of a watching cat.
		"twitch": {"smooth": false, "steps": [[0.11, {&"tip_pulse": 1.0}], [0.11, {&"tip_pulse": -0.4}], [0.11, {&"tip_pulse": 0.8}], [0.11, {&"tip_pulse": 0.0}]]},
		# A fast shiver along the whole tail, as when a cat greets someone it likes.
		"quiver": {"smooth": false, "steps": [[0.15, {&"quiver": 1.0}], [0.7, {}], [0.25, {&"quiver": 0.0}]]},
	}


	## One resting shape of the tail: each bone's pose, and the axes it swings and lifts about, in the bone's own space.
	class RestingShape:
		var poses: Array[Quaternion] = []
		var swing_axes: PackedVector3Array = []
		var lift_axes: PackedVector3Array = []


	## 1 stands the fur on her tail on end, as when a cat is alarmed; 0 is fur lying flat.
	var bristle: float = 0.0:
		set(value):
			bristle = value
			for material: ShaderMaterial in _body.tail_bristle_materials:
				material.set_shader_parameter(&"bristle", value)
	## 1 bends the tail along its length toward her left, -1 toward her right.
	var swing: float = 0.0
	## 1 raises the tail a little along its length, -1 lets it droop.
	var lift: float = 0.0
	## Turns the whole tail at its root without bending it: 1 points it straight out toward her left, -1 toward her right.
	var aim: float = 0.0
	## Curls the tail up on itself, tightest at the tip; the sign picks which way it curls.
	var coil: float = 0.0

	## Passing movements laid over `swing`, so flicks and idle twitches never disturb a held pose:
	## a push at the base that travels down the tail, a swing of the root, a curl of the last third
	## only, and a fast shiver. GESTURES plays on these.
	var pulse: float = 0.0
	var aim_pulse: float = 0.0
	var tip_pulse: float = 0.0
	var quiver: float = 0.0
	## Laid over `swing` while she walks: her tail swings from side to side against the sway of her hips.
	var walk_sway: float = 0.0

	## The resting shape the tail holds or is moving into; change it with set_shape().
	var shape: String = "up"
	var shape_blend: float = 1.0
	## Where the tail tip is being sent ("" when it is free), and how strongly: 0 not at all, 1 fully.
	var reach_place: String = ""
	var reach_weight: float = 0.0
	## A reach moves from one place to another round her back; this is how far along it is.
	var reach_blend: float = 1.0
	## Seconds her body has been running, which times the tail's quiver; MsWaterBody counts them.
	var clock_seconds: float = 0.0

	var _body: MsWaterBody
	var _skeleton: Skeleton3D
	var _keep_outs: MsWaterKeepOuts
	var _bones: PackedInt32Array = []
	var _shapes: Dictionary[String, RestingShape] = {}
	## The pose the tail was in when its shape last changed, so a new shape always starts from where the tail is.
	var _from_poses: Array[Quaternion] = []
	var _reach_from: Vector3 = Vector3.ZERO
	var _side: PackedFloat32Array = []
	var _side_speed: PackedFloat32Array = []
	var _lift: PackedFloat32Array = []
	var _lift_speed: PackedFloat32Array = []
	var _chain: MsWaterChain
	var _reach_point: Vector3 = Vector3.ZERO
	var _settle: bool = false
	## Her hips' own "right" as built, which the tail's root is tipped back about when she is on all fours.
	var _hips_right: Vector3
	var _paws: Dictionary[String, int] = {}


	func _init(body: MsWaterBody) -> void:
		_body = body
		_skeleton = body.skeleton
		_keep_outs = body.keep_outs
		_hips_right = (_skeleton.get_bone_global_rest(body.bones.find("Hips")).basis.inverse() * Vector3.RIGHT).normalized()
		_paws = {"her_left_paw": body.bones.find("LeftHand"), "her_right_paw": body.bones.find("RightHand")}
		var index: int = _skeleton.find_bone("Tail1")
		while index >= 0:
			_bones.append(index)
			index = _skeleton.find_bone("Tail%d" % (_bones.size() + 1))
		if _bones.is_empty(): return
		for name: String in SHAPES:
			_shapes[name] = _build_shape(name)
		_from_poses = _shapes[shape].poses.duplicate()
		_side.resize(_bones.size())
		_side_speed.resize(_bones.size())
		_lift.resize(_bones.size())
		_lift_speed.resize(_bones.size())
		_side.fill(0.0)
		_side_speed.fill(0.0)
		_lift.fill(0.0)
		_lift_speed.fill(0.0)
		_chain = MsWaterChain.new(_skeleton, _bones)
		_chain.keep_out = _keep_out
		_chain.contacts_fixed = true  # body/room collision shapes are placed once before the body's substeps
		# The tail keeps its solved shape from step to step, so when something is in its way it slides
		# round it instead of jumping to the other side.
		_chain.passes = 4
		_chain.follow = FOLLOW


	static func gesture_names() -> PackedStringArray:
		return PackedStringArray(GESTURES.keys())


	## Plays one of GESTURES. Returns the tween to await.
	func play(gesture: String) -> Tween:
		assert(GESTURES.has(gesture), "unknown tail gesture: " + gesture)
		var tween: Tween = _body.dial_tween()
		if GESTURES[gesture]["smooth"]:
			tween.set_trans(Tween.TRANS_SINE)
		for segment: Array in GESTURES[gesture]["steps"]:
			var seconds: float = segment[0]
			var targets: Dictionary = segment[1]
			if targets.is_empty():
				tween.tween_interval(seconds)
			var first: bool = true
			for dial: StringName in targets:
				(tween if first else tween.parallel()).tween_property(self, NodePath(String(dial)), targets[dial], seconds)
				first = false
		return tween


	## Eases the tail into a named resting shape. Returns the tween to await, or null when seconds is 0.
	func set_shape(to: String, seconds: float = 0.6) -> Tween:
		assert(to in SHAPES, "unknown tail shape: " + to)
		if to == shape:
			return null
		for i: int in _bones.size():
			_from_poses[i] = _from_poses[i].slerp(_shapes[shape].poses[i], shape_blend)
		shape = to
		if seconds <= 0.0:
			shape_blend = 1.0
			return null
		shape_blend = 0.0
		var tween: Tween = _body.dial_tween().set_trans(Tween.TRANS_SINE)
		tween.tween_property(self, ^"shape_blend", 1.0, seconds)
		return tween


	## The part of a turn on the spot in which her flung tail (FLUNG_OUT straight out behind her) would come
	## within OFF_ROOM and FLUNG_SPARE of one of `boxes` standing at its heights (FLUNG_HEIGHTS): the first and
	## last share of the turn (0 to 1) in which it would, or (-1, -1) if it never would. She stands at `standing`
	## (skeleton space) facing `facing` (radians about up, as MsWaterBody.facing) and turns `direction` (1 or -1)
	## a whole turn.
	static func flung_into(boxes: Array[MsWaterRoom.Box], standing: Vector3, facing: float, direction: float) -> Vector2:
		var near: Array[MsWaterRoom.Box] = boxes.filter(func(box: MsWaterRoom.Box) -> bool:
			var heights: Vector2 = box.heights()
			return heights.y > FLUNG_HEIGHTS.x and heights.x < FLUNG_HEIGHTS.y)
		var found: Vector2 = Vector2(-1.0, -1.0)
		for k: int in TURN_SAMPLES + 1:
			var share: float = float(k) / float(TURN_SAMPLES)
			var behind: Vector3 = Basis(Vector3.UP, facing + direction * share * TAU) * Vector3(0.0, 0.0, -1.0)
			var along: float = 0.0
			var meets: bool = false
			while along <= FLUNG_OUT and not meets:
				var point: Vector3 = standing + behind * along
				meets = near.any(func(box: MsWaterRoom.Box) -> bool: return box.gap_across_floor(point) < OFF_ROOM + FLUNG_SPARE)
				along += ALONG_STEP
			if meets:
				if found.x < 0.0:
					found.x = share
				found.y = share
		return found


	## Sends the tail tip to a named place, bending the tail round her body to get there. Returns the tween to await.
	func reach(place: String, seconds: float = 0.8) -> Tween:
		assert(place in PLACES, "unknown tail place: " + place)
		return reach_to(place_of(place), seconds, place)


	## Sends the tail tip to a point in her own space (Y up, Z toward her front, in head radii, from where
	## she stands on the stage and turned with her), so a tail held somewhere goes with her when she walks.
	func reach_to(point: Vector3, seconds: float = 0.8, label: String = "point") -> Tween:
		# Already reaching: travel from where the tip is being held to the new place. Otherwise the
		# strength alone eases in, from the tail's own pose.
		var travelling: bool = reach_weight > 0.01
		_reach_from = _body.from_floor(_reach_now()) if travelling else point
		_reach_point = point
		reach_place = label
		reach_blend = 0.0 if travelling else 1.0
		var tween: Tween = _ease_reach(1.0, seconds)
		if travelling:
			tween.parallel().tween_property(self, ^"reach_blend", 1.0, maxf(seconds, 0.01))
		return tween


	## Lets the tail go back to its shape.
	func release(seconds: float = 0.8) -> Tween:
		reach_place = ""
		return _ease_reach(0.0, seconds)


	## Where one of PLACES is at this moment, in her own space (see reach_to).
	func place_of(place: String) -> Vector3:
		match place:
			"her_left_paw", "her_right_paw":
				return _body.from_floor(_skeleton.get_bone_global_pose(_paws[place]).origin) + Vector3(0.0, -0.2, -0.25)
			"floor_her_left":
				return Vector3(1.7, _body.bones.layout.ground_y + 0.3, -0.8)
			"floor_her_right":
				return Vector3(-1.7, _body.bones.layout.ground_y + 0.3, -0.8)
			"front":
				return Vector3(0.4, -3.9, 1.7)
			_:
				return Vector3(0.0, 0.5 + _body.bones.layout.head_lift, -1.5)  # behind her head


	## Jumps the travelling wave to where it would come to rest; used when a still picture is wanted at once.
	func settle() -> void:
		_side.fill(swing + pulse)
		_lift.fill(lift)
		_side_speed.fill(0.0)
		_lift_speed.fill(0.0)
		_settle = true
		apply()


	## Advances the follow-through chain: the first bone chases what was asked, each later bone chases the one before.
	func step(seconds: float) -> void:
		var side_before: float = swing + pulse + walk_sway
		var lift_before: float = lift
		for i: int in _bones.size():
			_side_speed[i] += (STIFFNESS * (side_before - _side[i]) - DAMPING * _side_speed[i]) * seconds
			_side[i] += _side_speed[i] * seconds
			_lift_speed[i] += (STIFFNESS * (lift_before - _lift[i]) - DAMPING * _lift_speed[i]) * seconds
			_lift[i] += _lift_speed[i] * seconds
			side_before = _side[i]
			lift_before = _lift[i]


	## Poses the tail's bones: its shape, aim and wave, then the chain's say on where it may be.
	func apply(reuse_contacts: bool = false, steps: int = 1) -> void:
		if _chain == null: return
		var to: RestingShape = _shapes[shape]
		var last: float = maxf(float(_bones.size() - 1), 1.0)
		var pose: Array[Quaternion] = []
		for i: int in _bones.size():
			var along: float = float(i) / last
			var envelope: float = 0.8 + 0.4 * along  # the tip moves a little more than the base
			var side: float = (_side[i] + tip_pulse * smoothstep(0.55, 0.9, along)) * SWING_DEGREES * envelope
			side += quiver * 3.0 * sin(clock_seconds * 75.0 + float(i) * 0.9)
			var rotation: Quaternion = _from_poses[i].slerp(to.poses[i], shape_blend)
			if i == 0:
				# Her tail's shapes are drawn for her standing. When her hips tip forward for all fours the
				# tail is tipped back by as much where it roots, so up is still up.
				rotation = Quaternion(_hips_right, -deg_to_rad(_body.all_fours * MsWaterBody.ALL_FOURS_PITCH_DEGREES)) * rotation
				rotation *= Quaternion(to.swing_axes[0], deg_to_rad((aim + aim_pulse) * AIM_DEGREES))
			rotation *= Quaternion(to.swing_axes[i], deg_to_rad(side))
			var lifted: float = _lift[i] * LIFT_DEGREES * envelope + coil * COIL_DEGREES * along * along
			rotation *= Quaternion(to.lift_axes[i], deg_to_rad(lifted))
			pose.append(rotation)
		# The shape, aim and wave say where the tail wants to be; the chain then keeps it out
		# of her body and the floor and, when she is reaching, bends it to put the tip on the target.
		_chain.reach_target = _reach_now()
		_chain.reach_weight = reach_weight
		_chain.step(pose, _settle, reuse_contacts, steps)
		_settle = false


	## Where the tail tip is being sent at this moment. Between two places it goes round her back at a
	## steady angle, height and distance, never through her.
	func _reach_now() -> Vector3:
		if reach_blend >= 1.0:
			return _body.on_floor(_reach_point)
		var centre: Vector3 = _body.from_floor(_keep_outs.hips_moved.origin)
		var from: Vector3 = _reach_from - centre
		var to: Vector3 = _reach_point - centre
		# Angles are measured from straight behind her, so going from one to another never crosses her front.
		var angle: float = lerpf(atan2(from.x, -from.z), atan2(to.x, -to.z), reach_blend)
		var distance: float = lerpf(Vector2(from.x, from.z).length(), Vector2(to.x, to.z).length(), reach_blend)
		return _body.on_floor(centre + Vector3(sin(angle) * distance, lerpf(from.y, to.y, reach_blend), -cos(angle) * distance))


	func _ease_reach(weight: float, seconds: float) -> Tween:
		var tween: Tween = _body.dial_tween().set_trans(Tween.TRANS_SINE)
		tween.tween_property(self, ^"reach_weight", weight, maxf(seconds, 0.01))
		return tween


	## Moves a tail joint out of the robe, up off the floor and out of the things in the room.
	func _keep_out(point: Vector3, joint: int) -> Vector3:
		point.y = maxf(point.y, _body.bones.layout.ground_y + _body.bones.layout.tail_off_floor)
		if joint < FREE_JOINTS:
			return point
		var scale: float = TIP_CLOSER if joint == _bones.size() else 1.0
		point = _keep_outs.push_out_of_tail_blockers(point, scale)
		return _keep_outs.push_out_of_room(_keep_outs.robe.push_out(point, RADIUS * scale), OFF_ROOM)


	## Which way each tail bone points in a named shape, as a unit vector in model space (Y up, Z front).
	func _direction(in_shape: String, along: float, rest: Vector3) -> Vector3:
		var up_from_back: float  # degrees: 0 points straight back, 90 straight up, -90 straight down
		match in_shape:
			"straight_back":
				up_from_back = 4.0
			"question":
				up_from_back = 60.0 + 30.0 * smoothstep(0.0, 0.4, along) - 150.0 * smoothstep(0.6, 1.0, along)
			"low":
				up_from_back = -75.0 + 75.0 * smoothstep(0.4, 1.0, along)  # down, then trailing back along the ground
			"tucked":
				up_from_back = -80.0 - 110.0 * along
			"arched":
				up_from_back = 75.0 - 170.0 * smoothstep(0.15, 0.95, along)  # up from her back, over, and down: a frightened cat's hoop
			_:
				return rest
		var angle: float = deg_to_rad(up_from_back)
		return Vector3(0.0, sin(angle), -cos(angle))


	func _build_shape(of: String) -> RestingShape:
		var built: RestingShape = RestingShape.new()
		var parent: Basis = _skeleton.get_bone_global_rest(_skeleton.get_bone_parent(_bones[0])).basis
		var last: float = maxf(float(_bones.size() - 1), 1.0)
		for i: int in _bones.size():
			var rest: Basis = _skeleton.get_bone_global_rest(_bones[i]).basis.orthonormalized()
			var rest_direction: Vector3 = rest.y  # bones point along their own Y
			var direction: Vector3 = _direction(of, float(i) / last, rest_direction)
			var posed: Basis = Basis(Quaternion(rest_direction, direction)) * rest
			built.poses.append((parent.inverse() * posed).get_rotation_quaternion())
			# A swing carries the bone sideways whatever way it points; a lift turns it in the up-and-back plane.
			var swing_axis: Vector3 = direction.cross(Vector3.RIGHT)
			swing_axis = swing_axis.normalized() if swing_axis.length() > 0.3 else Vector3.UP
			built.swing_axes.append((posed.inverse() * swing_axis).normalized())
			built.lift_axes.append((posed.inverse() * Vector3.RIGHT).normalized())
			parent = posed
		return built


class MsWaterKeepOuts extends RefCounted:
	## Where her body is, as simple shapes for her clothes and her tail to be kept out of: her legs,
	## arms, paws and trunk as rounded rods, and her robe and chest in the shapes they were built,
	## carried by her hips, her back and her chest. The shapes are made once and moved to her bones each step.

	## Radii of the simple shapes cloth is kept out of: her legs, her arms inside the sleeves, and her trunk.
	const LEG_RADIUS: float = 0.36
	const ARM_RADIUS: float = 0.21
	const TRUNK_RADIUS: float = 0.46
	const PAW_RADIUS: float = 0.27
	## How far past her wrist her paw reaches.
	const PAW_LENGTH: float = 0.4
	## How far the tail's centre line keeps from her arms and neck, and from the cloth hanging in her sleeves.
	const TAIL_FROM_ARM: float = 0.62
	const TAIL_FROM_SLEEVE: float = 0.55
	const TAIL_FROM_HEAD: float = 1.25


	## A rounded rod between two points that cloth is pushed out of.
	class Capsule:
		var from: Vector3:
			set(value):
				from = value
				_place()
		var to: Vector3:
			set(value):
				to = value
				_place()
		var radius: float
		var _line: Vector3
		var _denominator: float
		var _low: Vector3
		var _high: Vector3

		func _init(p_from: Vector3, p_to: Vector3, p_radius: float) -> void:
			from = p_from
			to = p_to
			radius = p_radius

		func _place() -> void:
			_line = to - from
			_denominator = maxf(_line.length_squared(), 1e-6)
			_low = from.min(to)
			_high = from.max(to)

		func nearest(point: Vector3) -> Vector3:
			return from + _line * clampf((point - from).dot(_line) / _denominator, 0.0, 1.0)

		func bounds() -> AABB:
			return AABB(_low, _high - _low).grow(radius)

		## How far along the line from one point to another the place nearest `point` is: 0 at `start`, 1 at `end`.
		static func along(point: Vector3, start: Vector3, end: Vector3) -> float:
			var line: Vector3 = end - start
			return clampf((point - start).dot(line) / maxf(line.length_squared(), 1e-6), 0.0, 1.0)

		## The place on the line from one point to another that is nearest `point`.
		static func nearest_on(point: Vector3, start: Vector3, end: Vector3) -> Vector3:
			return start + (end - start) * along(point, start, end)

		## `scale` shrinks the shape for something allowed closer in.
		func push_out(point: Vector3, scale: float = 1.0) -> Vector3:
			var r: float = radius * scale
			if point.x < _low.x - r or point.x > _high.x + r or point.y < _low.y - r or point.y > _high.y + r or point.z < _low.z - r or point.z > _high.z + r:
				return point
			var near: Vector3 = nearest(point)
			var away: Vector3 = point - near
			if away.length() >= r:
				return point
			if away.length() < 1e-4:
				away = _line.cross(Vector3.FORWARD) if absf(_line.normalized().dot(Vector3.FORWARD)) < 0.9 else _line.cross(Vector3.RIGHT)
			return near + away.normalized() * radius * scale

		## For cloth that hangs round a limb. A point inside the shape, or behind it as seen along
		## `outward`, is moved to the shape's surface on the `outward` side. Pushing a point out the
		## nearest way can leave it on the wrong side of a limb that has swung through where it was.
		## The shape may be thicker than its radius, by `wider_from` at its start and `wider_to` at its end.
		func push_past(point: Vector3, outward: Vector3, wider_from: float = 0.0, wider_to: float = 0.0) -> Vector3:
			var where: float = clampf((point - from).dot(_line) / _denominator, 0.0, 1.0)
			var nearest_point: Vector3 = from + _line * where
			var thick: float = radius + lerpf(wider_from, wider_to, where)
			var away: Vector3 = point - nearest_point
			var across: Vector3 = away - outward * away.dot(outward)
			if across.length() >= thick:
				return point
			var clear: float = sqrt(thick * thick - across.length_squared())
			return point if away.dot(outward) >= clear else nearest_point + across + outward * clear


	## Where her hips and her chest are now compared with their rest poses.
	var hips_moved: Transform3D = Transform3D.IDENTITY
	var chest_moved: Transform3D = Transform3D.IDENTITY
	## Her robe and her chest in the shapes they were built, riding with her hips and her chest.
	var robe: RingedShape
	var chest: TorsoSurface
	## Her leg bones, upper then lower, her left leg first.
	var legs: Array[Capsule] = []
	## For each side, that arm's upper arm, forearm and paw.
	var arms: Dictionary[BodySide, Array] = {}
	## Her trunk, from her hips to her neck: a rod for each bone of her back, so it bends as her back does.
	var trunk: Array[Capsule] = []
	## How her back's own dials have bent it, joint by joint from the bottom, as if her hips had not
	## moved (MsWaterBody sets it as it poses her; see MsWaterBody.SPINE_CHAIN). Her robe above her hips
	## and her trunk follow it. Breathing, a hunch and a sway are left out of it: they move her too little to matter.
	var back_bends: Array[Transform3D] = []
	## The root of her tail (its first three joints), as rods MsWaterTail.RADIUS round, as it was posed last.
	var tail_root: Array[Capsule] = []
	## The line down the middle of her legs: her hips, between her knees, between her ankles.
	var legs_middle: PackedVector3Array = []
	## What her tail stays clear of besides her robe: her neck and head, her arms, and the cloth hanging in each sleeve.
	var tail_blockers: Array[Capsule] = []
	## The things standing in the room with her (the blackboard, when it is on the stage), which her tail
	## and her hanging clothes keep out of as well; empty when she stands alone.
	var room: MsWaterRoom = MsWaterRoom.new()
	## The room's boxes in her skeleton's space, where her chains are solved: placed each step.
	var room_boxes: Array[MsWaterRoom.Box] = []

	var _bones: MsWaterBones
	var _skeleton: Skeleton3D
	var _hips: int
	var _chest: int
	var _neck: int
	var _head: int
	## Her back's bones, bottom first, and how high each starts as built.
	var _back: PackedInt32Array = []
	var _back_starts: PackedFloat32Array = []
	## For each side: upper leg, lower leg, foot, upper arm, lower arm, hand.
	var _limb_bones: Dictionary[BodySide, PackedInt32Array] = {}
	## Her tail's first three bones.
	var _tail_bones: PackedInt32Array = []
	var _neck_blocker: Capsule
	var _head_blocker: Capsule
	var _arm_blockers: Array[Capsule] = []
	var _sleeve_blockers: Array[Capsule] = []
	var _trunk_bounds: AABB
	var _room_bounds: AABB
	var _room_padding: float = 0.0
	var _tail_bounds: AABB
	var _tail_radius: float = 0.0


	func _init(bones: MsWaterBones) -> void:
		_bones = bones
		_skeleton = bones.skeleton
		_hips = bones.find("Hips")
		_chest = bones.find("Chest")
		_neck = bones.find("Neck")
		_head = bones.find("Head")
		for bone: String in MsWaterBody.SPINE_CHAIN:
			_back.append(bones.find(bone))
			_back_starts.append(bones.rest_origin(_back[-1]).y)
			back_bends.append(Transform3D.IDENTITY)
			trunk.append(_rod(TRUNK_RADIUS))
		trunk.append(_rod(TRUNK_RADIUS))
		robe = RingedShape.new(bones.layout.robe_rings, bones.layout.skirt_top_y)
		chest = TorsoSurface.new(bones.layout)
		for side: BodySide in BodySide.both():
			var found: PackedInt32Array = []
			for part: String in ["UpperLeg", "LowerLeg", "Foot", "UpperArm", "LowerArm", "Hand"]:
				found.append(bones.find(side.bone(part)))
			_limb_bones[side] = found
			legs.append(_rod(LEG_RADIUS))
			legs.append(_rod(LEG_RADIUS))
			arms[side] = [_rod(ARM_RADIUS), _rod(ARM_RADIUS), _rod(PAW_RADIUS)]
			_arm_blockers.append(_rod(TAIL_FROM_ARM))
			_arm_blockers.append(_rod(TAIL_FROM_ARM))
		if _skeleton.find_bone("Tail1") >= 0:
			for joint: int in 2:
				_tail_bones.append(bones.find("Tail%d" % (joint + 1)))
				tail_root.append(_rod(MsWaterTail.RADIUS))
			_tail_bones.append(bones.find("Tail3"))
		_neck_blocker = _rod(TAIL_FROM_ARM)
		_head_blocker = _rod(TAIL_FROM_HEAD)


	## Moves the shapes to where her hips, legs, arms and trunk are now. `sleeves` are the bone chains
	## her sleeves hang on.
	func place(sleeves: Array[MsWaterChain]) -> void:
		room_boxes = room.boxes_in(_skeleton.global_transform)
		if not room_boxes.is_empty():
			_room_bounds = room_boxes[0].bounds()
			_room_padding = 0.0
			for box: MsWaterRoom.Box in room_boxes:
				_room_bounds = _room_bounds.merge(box.bounds())
				_room_padding = maxf(_room_padding, box.margin_scale())
		hips_moved = _bones.moved(_hips)
		chest_moved = _bones.moved(_chest)
		robe.moved = hips_moved
		# Below her back the robe rides her hips; each band above rides the bone of her back it is built on.
		robe.band_starts = _back_starts
		robe.band_moved.resize(back_bends.size() + 1)
		robe.band_moved[0] = hips_moved
		for i: int in back_bends.size():
			robe.band_moved[i + 1] = hips_moved * back_bends[i]
		robe.bands_placed()
		chest.moved = chest_moved
		var both: Array[BodySide] = BodySide.both()
		for i: int in both.size():
			var bones: PackedInt32Array = _limb_bones[both[i]]
			_span(legs[i * 2], bones[0], bones[1])
			_span(legs[i * 2 + 1], bones[1], bones[2])
			var arm: Array = arms[both[i]]
			var upper: Capsule = arm[0]
			var forearm: Capsule = arm[1]
			_span(upper, bones[3], bones[4])
			_span(forearm, bones[4], bones[5])
			var paw: Capsule = arm[2]
			paw.from = _at(bones[5])
			paw.to = _at(bones[5])
			paw.to += (paw.to - _at(bones[4])).normalized() * PAW_LENGTH
			_span(_arm_blockers[i * 2], bones[3], bones[4])
			_span(_arm_blockers[i * 2 + 1], bones[4], bones[5])
		_place_trunk()
		for i: int in tail_root.size():
			_span(tail_root[i], _tail_bones[i], _tail_bones[i + 1])
		legs_middle = [_at(_hips), (legs[0].to + legs[2].to) * 0.5, (legs[1].to + legs[3].to) * 0.5]
		# The tail also stays clear of her arms, her neck and the cloth hanging in each sleeve (as it hung a moment ago).
		var head_centre: Vector3 = _bones.moved(_head) * _bones.head_centre_at_rest()
		_span(_neck_blocker, _neck, _head)
		_head_blocker.from = head_centre
		_head_blocker.to = head_centre
		tail_blockers.clear()
		tail_blockers.append(_neck_blocker)
		tail_blockers.append(_head_blocker)
		tail_blockers.append_array(_arm_blockers)
		while _sleeve_blockers.size() < sleeves.size():
			_sleeve_blockers.append(_rod(TAIL_FROM_SLEEVE))
		for i: int in sleeves.size():
			if sleeves[i].root() != sleeves[i].tip():
				_sleeve_blockers[i].from = sleeves[i].root()
				_sleeve_blockers[i].to = sleeves[i].tip()
				tail_blockers.append(_sleeve_blockers[i])
		_tail_bounds = tail_blockers[0].bounds()
		_tail_radius = 0.0
		for blocker: Capsule in tail_blockers:
			_tail_bounds = _tail_bounds.merge(blocker.bounds())
			_tail_radius = maxf(_tail_radius, blocker.radius)


	func push_out_of_tail_blockers(point: Vector3, scale: float) -> Vector3:
		if not _tail_bounds.grow(maxf(scale - 1.0, 0.0) * _tail_radius + 1e-6).has_point(point):
			return point
		for blocker: Capsule in tail_blockers:
			point = blocker.push_out(point, scale)
		return point


	## Her trunk runs from her hips to her neck through the joints of her back. Each joint is put on the
	## line from her hips to her neck where it lies at rest (so with her back unbent the rods lie along
	## that one line, as one rod always did) and carried by her hips and by how her back is bent below it.
	## What else moves her neck (a sway, a breath, a hunch: turns her back's dials do not make) is spread
	## along the line, none of it at her hips and all of it at her neck.
	func _place_trunk() -> void:
		var from: Vector3 = _at(_hips)
		var to: Vector3 = _at(_neck)
		var bottom: float = _bones.rest_origin(_hips).y
		var top: float = _bones.rest_origin(_neck).y
		var built_from: Vector3 = _bones.rest_origin(_hips)
		var built_to: Vector3 = _bones.rest_origin(_neck)
		# Where her neck would be from her hips and her back's dials alone, and what else has moved it.
		var leftover: Vector3 = to - hips_moved * (back_bends[-1] * built_to)
		var points: PackedVector3Array = [from]
		for i: int in _back.size():
			var share: float = (_bones.rest_origin(_back[i]).y - bottom) / (top - bottom)
			var on_line: Vector3 = built_from.lerp(built_to, share)
			# A joint is carried by the bone below it; the first is carried by her hips alone.
			var carried: Vector3 = on_line if i == 0 else back_bends[i - 1] * on_line
			points.append(hips_moved * carried + leftover * share)
		points.append(to)
		for i: int in trunk.size():
			trunk[i].from = points[i]
			trunk[i].to = points[i + 1]
		_trunk_bounds = trunk[0].bounds()
		for i: int in range(1, trunk.size()):
			_trunk_bounds = _trunk_bounds.merge(trunk[i].bounds())


	## Pushes a point out of her trunk, from the rod nearest it. Pushed out of each rod in turn, a point
	## beside one rod could be pushed off the rounded end of the next, the wrong way.
	func push_out_of_trunk(point: Vector3) -> Vector3:
		if not _trunk_bounds.has_point(point):
			return point
		var nearest: Capsule = trunk[0]
		var least: float = INF
		for rod: Capsule in trunk:
			var distance: float = Capsule.nearest_on(point, rod.from, rod.to).distance_squared_to(point)
			if distance < least:
				least = distance
				nearest = rod
		return nearest.push_out(point)


	## Whether `point` is inside her body, or nearer it than `margin`: her trunk, her legs, her tail's root,
	## her robe as built and her head (a head radius round its middle), as they are placed now. For keeping a held thing out of her.
	func inside_her(point: Vector3, margin: float) -> bool:
		for rod: Capsule in trunk + legs + tail_root:
			if Capsule.nearest_on(point, rod.from, rod.to).distance_to(point) < rod.radius + margin:
				return true
		if point.distance_to(_head_blocker.from) < 1.0 + margin:
			return true
		return not robe.rings.is_empty() and not robe.push_out(point, margin).is_equal_approx(point)


	## Pushes a point of her tail or clothes out of the things in the room, kept `margin` clear of each
	## (how thick the part is round the point).
	func push_out_of_room(point: Vector3, margin: float) -> Vector3:
		if room_boxes.is_empty() or not _room_bounds.grow(margin * _room_padding + 1e-6).has_point(point):
			return point
		return MsWaterRoom.push_out_of(room_boxes, point, margin)


	## A rod of a given thickness, yet to be put anywhere.
	func _rod(radius: float) -> Capsule:
		return Capsule.new(Vector3.ZERO, Vector3.ZERO, radius)


	## Where a bone's head is now.
	func _at(bone: int) -> Vector3:
		return _skeleton.get_bone_global_pose(bone).origin


	## Lays a rod from one bone's head to another's.
	func _span(rod: Capsule, from_bone: int, to_bone: int) -> void:
		rod.from = _at(from_bone)
		rod.to = _at(to_bone)


class MsWaterClothes extends RefCounted:
	## Her clothes as they hang on bones, a part of MsWaterBody: the skirt, sleeves, necklace and bow are
	## chains of bones that hang, trail behind her movements and swing, and each kind has a rule that
	## keeps it out of her body and off the rest of her clothes.

	const Capsule := MsWaterKeepOuts.Capsule

	## Bones whose names contain one of these are cloth: they hang, and trail behind her movements.
	const CLOTH_MARKS: PackedStringArray = ["Skirt", "Sleeve", "Necklace", "Bow"]
	## The bow's loops are soft: they bob a little on their own bones. Its hanging ends ride the skirt and
	## swing a little further, never coming closer to the cloth than they lie at rest.
	const BOW_LOOP_FOLLOW: float = 0.04
	const BOW_LOOP_DRAG: float = 0.08
	const BOW_LOOP_SWING_DEGREES: float = 26.0
	const BOW_END_FOLLOW: float = 0.03
	const BOW_END_DRAG: float = 0.08
	const BOW_END_SWING_DEGREES: float = 24.0
	## Her necklace is small and heavy: it catches up quickly, swings a little and settles, and may only swing so far.
	const NECKLACE_FOLLOW: float = 0.02
	const NECKLACE_DRAG: float = 0.07
	const NECKLACE_SWING_DEGREES: float = 40.0
	## How quickly cloth catches up with where it should hang, and how much of its swing it loses, each step.
	const CLOTH_FOLLOW: float = 0.008
	const CLOTH_DRAG: float = 0.04
	## The skirt hangs from her hips but is tied at the waist, so it turns this much of the way with her waist.
	const SKIRT_TURN_SHARE: float = 0.5
	## Cloth flies outward when she spins: flare per (radian a second) squared, and the most it may reach.
	const FLARE_PER_SPIN: float = 0.004
	const FLARE_MOST: float = 0.4
	## How far the sides of the skirt are drawn out when she holds it.
	const SKIRT_HOLD_FLARE: float = 0.45
	## The most a cloth bone may swing from where it hangs, in degrees.
	const SKIRT_SWING_DEGREES: float = 32.0
	const SLEEVE_SWING_DEGREES: float = 35.0
	## Sleeves are short and heavy next to the skirt: they catch up sooner and lose their swing faster.
	const SLEEVE_FOLLOW: float = 0.02
	const SLEEVE_DRAG: float = 0.12
	## How much further than MsWaterKeepOuts.LEG_RADIUS her skirt is held off her knees and shins.
	const SKIRT_OFF_SHIN: float = 0.22
	## Her two legs taken as one rod down the middle of them: its radius in front and behind (to each
	## side it is wider by how far apart her legs are), and how much thicker it is at her knees.
	const LEGS_TOGETHER_RADIUS: float = 0.3
	const SKIRT_OFF_KNEE: float = 0.18
	## How far hanging sleeve cloth keeps from the robe, and from the other arm as a multiple of that arm's own size.
	const SLEEVE_OFF_ROBE: float = 0.05
	const SLEEVE_HEM_OFF_ROBE: float = 0.14
	const SLEEVE_OFF_OTHER_ARM: float = 1.4
	## How far every hanging cloth's joints keep from the things in the room (MsWaterKeepOuts.room): about
	## the cloth's own thickness with its line, so the cloth between two joints stays out of a board's face too.
	const CLOTH_OFF_ROOM: float = 0.1

	## 1 draws the sides of her skirt out, as when she holds it to curtsey; 0 lets it hang.
	var skirt_hold: float = 0.0

	## Every chain of cloth bones, and those of her sleeves.
	var chains: Array[MsWaterChain] = []
	var sleeves: Array[MsWaterChain] = []

	var _body: MsWaterBody
	var _skeleton: Skeleton3D
	var _keep_outs: MsWaterKeepOuts
	var _skirt_sides: Array[MsWaterChain] = []
	## How far off her chest each joint of the necklace lies as built (see _keep_necklace_out).
	var _necklace_off_chest: PackedFloat32Array = []
	## How far out from the middle of her her hip joint is, as built.
	var _hip_out: float
	var _skirts: Array[SkirtContact] = []


	## Geometry shared by every point/pass of one skirt chain. Placed once with the body's collision shapes.
	class SkirtContact:
		var middle: Array[Capsule] = [Capsule.new(Vector3.ZERO, Vector3.ZERO, 0.0), Capsule.new(Vector3.ZERO, Vector3.ZERO, 0.0)]
		var outward: PackedVector3Array = [Vector3.ZERO, Vector3.ZERO]
		var legs: Array[Capsule]
		var radial: Vector3
		var _front: PackedFloat64Array = []

		func _init(azimuth: float, hip_out: float, leg_shapes: Array[Capsule]) -> void:
			radial = Vector3(sin(azimuth), 0.0, cos(azimuth))
			legs = leg_shapes
			for rod: Capsule in middle:
				rod.radius = LEGS_TOGETHER_RADIUS + absf(sin(azimuth)) * hip_out
			_front.resize(12)

		func place(facing: Basis, line: PackedVector3Array) -> void:
			var side: Vector3 = facing * radial
			for i: int in 2:
				middle[i].from = line[i]
				middle[i].to = line[i + 1]
				var down: Vector3 = (line[i + 1] - line[i]).normalized()
				var away: Vector3 = side - down * side.dot(down)
				outward[i] = away.normalized() if away.length() > 0.3 else Vector3.UP
			for part: int in 2:
				for i: int in 6:
					var rod: Capsule = middle[i] if i < 2 else legs[i - 2]
					_front[part * 6 + i] = maxf(rod.from.dot(outward[part]), rod.to.dot(outward[part])) + rod.radius \
						+ (SKIRT_OFF_KNEE if i < 2 else SKIRT_OFF_SHIN) + 1e-6

		func push(point: Vector3, _joint: int) -> Vector3:
			var part: int = 0 if middle[0].nearest(point).distance_squared_to(point) <= middle[1].nearest(point).distance_squared_to(point) else 1
			var side: Vector3 = outward[part]
			var at_front: float = point.dot(side)
			for i: int in 2:
				if at_front >= _front[part * 6 + i]:
					continue
				point = middle[i].push_past(point, side, 0.0 if i == 0 else SKIRT_OFF_KNEE, SKIRT_OFF_KNEE if i == 0 else 0.0)
				at_front = point.dot(side)
			for i: int in legs.size():
				if at_front >= _front[part * 6 + i + 2]:
					continue
				point = legs[i].push_past(point, side, 0.0 if i % 2 == 0 else SKIRT_OFF_SHIN, SKIRT_OFF_SHIN)
				at_front = point.dot(side)
			return point


	func _init(body: MsWaterBody) -> void:
		_body = body
		_skeleton = body.skeleton
		_keep_outs = body.keep_outs
		_hip_out = absf(body.bones.rest_origin(body.bones.find("LeftUpperLeg")).x)
		for bone: int in _skeleton.get_bone_count():
			# A chain starts at a cloth bone whose parent is not of its own kind, and runs down bones of that kind.
			if _is_cloth(bone) and _family(bone) != _family(_skeleton.get_bone_parent(bone)):
				var run: PackedInt32Array = [bone]
				var next: int = _next_in_chain(bone)
				while next >= 0:
					run.append(next)
					next = _next_in_chain(next)
				var chain: MsWaterChain = MsWaterChain.new(_skeleton, run)
				chain.set_end_length(_body.bones.layout.bone_lengths[_skeleton.get_bone_name(run[-1])])
				chain.hangs = true
				chain.follow = CLOTH_FOLLOW
				chain.drag = CLOTH_DRAG
				var chain_name: String = _skeleton.get_bone_name(bone)
				# Other collision rules read body/room shapes placed once per physics frame. Bow ends read
				# skirt bones that the preceding chain advances again in each substep.
				chain.contacts_fixed = not chain_name.begins_with("BowEnd")
				if chain_name.begins_with("Skirt"):
					chain.turn_bone = _skeleton.find_bone("Spine")
					chain.turn_share = SKIRT_TURN_SHARE
					chain.max_swing = deg_to_rad(SKIRT_SWING_DEGREES)
					var root: Vector3 = _skeleton.get_bone_global_rest(bone).origin
					var contact: SkirtContact = SkirtContact.new(atan2(root.x, root.z), _hip_out, _keep_outs.legs)
					_skirts.append(contact)
					chain.keep_out = contact.push
					# The chains at her sides are the ones her paws would hold: a quarter and three quarters of the way round.
					if absf(_skeleton.get_bone_global_rest(bone).origin.x) > absf(_skeleton.get_bone_global_rest(bone).origin.z) * 2.0:
						_skirt_sides.append(chain)
				elif chain_name.begins_with("Necklace"):
					chain.max_swing = deg_to_rad(NECKLACE_SWING_DEGREES)
					chain.follow = NECKLACE_FOLLOW
					chain.drag = NECKLACE_DRAG
					chain.keep_out = _keep_necklace_out
					# Joint 0 is where it hangs from; the bead and the drop's tip keep the clearance they were built with.
					_necklace_off_chest = [0.0]
					for joint_bone: int in [chain.bones[1], -1]:
						_necklace_off_chest.append(_keep_outs.chest.clearance(_necklace_joint_at_rest(chain, joint_bone)))
				elif chain_name.begins_with("BowLoop"):
					chain.max_swing = deg_to_rad(BOW_LOOP_SWING_DEGREES)
					chain.follow = BOW_LOOP_FOLLOW
					chain.drag = BOW_LOOP_DRAG
				elif chain_name.begins_with("BowEnd"):
					chain.max_swing = deg_to_rad(BOW_END_SWING_DEGREES)
					chain.follow = BOW_END_FOLLOW
					chain.drag = BOW_END_DRAG
					# Its link ends where the next link starts, or a bone's length along for the last one.
					var parent: int = _skeleton.get_bone_parent(bone)
					var rest: Transform3D = _skeleton.get_bone_global_rest(bone)
					var tip: Vector3 = rest.origin + rest.basis.y.normalized() * _body.bones.layout.bone_lengths[chain_name]
					var outward: Vector3 = (tip * Vector3(1.0, 0.0, 1.0)).normalized()
					var parent_rest: Transform3D = _skeleton.get_bone_global_rest(parent)
					chain.keep_out = _keep_bow_end_out.bind(parent, parent_rest.affine_inverse() * tip, (parent_rest.basis.inverse() * outward).normalized())
				else:
					chain.max_swing = deg_to_rad(SLEEVE_SWING_DEGREES)
					chain.follow = SLEEVE_FOLLOW
					chain.drag = SLEEVE_DRAG
					chain.keep_out = _keep_sleeve_out.bind(BodySide.left() if chain_name.begins_with("Left") else BodySide.right())
					sleeves.append(chain)
				_keep_out_of_room(chain)
				chains.append(chain)


	## Every cloth chain keeps out of the things standing in the room as well, after its own rule. With
	## nothing in the room the point comes back as it went in, so she hangs as she always did.
	func _keep_out_of_room(chain: MsWaterChain) -> void:
		var own: Callable = chain.keep_out
		var keep_outs: MsWaterKeepOuts = _keep_outs
		chain.keep_out = func(point: Vector3, joint: int) -> Vector3:
			var adjusted: Vector3 = own.call(point, joint) if own.is_valid() else point
			return keep_outs.push_out_of_room(adjusted, CLOTH_OFF_ROOM)


	## Jumps her clothes to where they would come to hang; used when a still picture is wanted at once.
	func settle() -> void:
		_keep_outs.place(sleeves)
		flare(0.0)  # at rest nothing is spinning
		for chain: MsWaterChain in chains:
			chain.step([], true)


	## Throws her clothes outward by `from_spin` (see FLARE_PER_SPIN), and the sides of her skirt by how far she holds them.
	func flare(from_spin: float) -> void:
		var facing: Basis = _body.facing()
		for skirt: SkirtContact in _skirts:
			skirt.place(facing, _keep_outs.legs_middle)
		_keep_outs.robe.flare = from_spin
		for chain: MsWaterChain in chains:
			chain.flare = from_spin + (skirt_hold * SKIRT_HOLD_FLARE if chain in _skirt_sides else 0.0)
			chain.flare_centre = _keep_outs.hips_moved.origin


	func _is_cloth(bone: int) -> bool:
		if bone < 0:
			return false
		var bone_name: String = _skeleton.get_bone_name(bone)
		for mark: String in CLOTH_MARKS:
			if bone_name.contains(mark):
				return true
		return false


	## Where a joint of the necklace is as built: the head of `bone`, or for -1 the far end of the chain's last bone.
	func _necklace_joint_at_rest(chain: MsWaterChain, bone: int) -> Vector3:
		if bone >= 0:
			return _skeleton.get_bone_global_rest(bone).origin
		var last: Transform3D = _skeleton.get_bone_global_rest(chain.bones[chain.bones.size() - 1])
		return last.origin + last.basis.y.normalized() * _body.bones.layout.bone_lengths[_skeleton.get_bone_name(chain.bones[chain.bones.size() - 1])]


	## Keeps the necklace lying on her chest and never in it: its bead and the tip of its drop may swing
	## away from her, but never come closer to her than they were built to lie.
	func _keep_necklace_out(point: Vector3, joint: int) -> Vector3:
		return _keep_outs.chest.push_out(point, _necklace_off_chest[joint])


	## A hanging end of the bow lies on the skirt. Measured from the skirt bone it rides, it may swing
	## away from the cloth but never comes closer to it than it lies at rest.
	func _keep_bow_end_out(point: Vector3, _joint: int, skirt_bone: int, rest_place: Vector3, outward: Vector3) -> Vector3:
		var carried: Transform3D = _skeleton.get_bone_global_pose(skirt_bone)
		var place: Vector3 = carried.affine_inverse() * point
		var depth: float = (place - rest_place).dot(outward)
		return point if depth >= 0.0 else carried * (place - outward * depth)


	func _family(bone: int) -> String:
		return "" if bone < 0 else _skeleton.get_bone_name(bone).rstrip("0123456789_")


	func _next_in_chain(bone: int) -> int:
		for child: int in _skeleton.get_bone_children(bone):
			if _family(child) == _family(bone):
				return child
		return -1


	## Sleeve cloth stays out of her trunk and robe, off its own arm, and off the other arm when her hands meet.
	func _keep_sleeve_out(point: Vector3, joint: int, side: BodySide) -> Vector3:
		# The bottom of the sleeve is wide, so it is held further off the robe than the part by her arm.
		point = _keep_outs.robe.push_out(_keep_outs.push_out_of_trunk(point), SLEEVE_OFF_ROBE + SLEEVE_HEM_OFF_ROBE * float(joint - 1))
		for arm: Capsule in _keep_outs.arms[side]:
			point = arm.push_out(point)
		for arm: Capsule in _keep_outs.arms[side.other()]:
			point = arm.push_out(point, SLEEVE_OFF_OTHER_ARM)
		return point


class MsWaterClothShapes extends RefCounted:
	## Her sleeves and sash ends as simulated cloth, when the body's simulate_cloth flag is on, and the shapes that
	## cloth is kept out of: her robe, the skirt as her sash ends meet it, and her arms, paws and legs.
	## A part of MsWaterBody, which puts the shapes where her bones are in every physics step.

	const Capsule := MsWaterKeepOuts.Capsule

	## Her forearm for simulated cloth: as thick as it was built (0.13) and a little over, so cloth lying
	## on it does not cut into her fur, and starting this far from elbow to wrist: nearer the joint a rod
	## this long would swing through the cloth pinned over her elbow whenever it bent. Her elbow has a
	## ball of its own.
	const FOREARM_IN_SLEEVE_RADIUS: float = 0.17
	const FOREARM_IN_SLEEVE_FROM: float = 0.35
	## Her elbow for simulated cloth: a ball, so a sleeve pulled tight round her bent elbow goes round
	## it and the elbow does not come through the cloth. It is larger than her arm because her elbow
	## sticks out when it bends and the cloth's points are far enough apart to cut a corner. Her arm is
	## built a little below the line of its bones, and the ball sits there with it, which keeps it clear
	## of the strip of sleeve pinned along the top of her arm.
	const ELBOW_IN_SLEEVE_RADIUS: float = 0.2
	const ELBOW_UNDER_BONES: float = 0.05
	## Physics layers for the shapes simulated cloth is kept out of: her robe, her upper arms and
	## elbows, and her forearms and paws. Only her sleeves are kept out of her upper arms and elbows; the
	## ends of her sash are not, so a bent arm does not push them about.
	## A sleeve is kept out of both upper arms, its own included. Its own is the
	## awkward one: up there the sleeve is sewn to the robe and pinned along the arm, with her side and
	## the fold of her elbow close by, and cloth caught between shapes with no room for it quivers (a
	## few points do, while she holds her elbows bent or kneels on all fours). But a sleeve that is open
	## at the cuff and not kept off its own upper arm ends up beside her arm, inside out, after any reach
	## for her face: bent double, her arm passes out through the side of the sleeve.
	const CLOTH_LAYER_ROBE: int = 1
	const CLOTH_LAYER_UPPER_ARMS: int = 2
	## Her forearms, paws and legs, which every piece of cloth is kept off.
	const CLOTH_LAYER_LIMBS: int = 8
	## Her skirt as the hanging ends of her sash meet it: the robe's shape from the waist down, a little
	## larger and rounder than the robe's own stand-in. Cloth cannot feel other cloth, only shapes like
	## these, and one that sits even a little inside the skirt leaves the ends lying in it.
	##
	## Down to where the skirt's chains start it is solid slices carried by her hips. Below that it is
	## panels, each carried by the skirt's own chains exactly as the cloth under it is: SKIRT_PANELS_PER_GAP
	## of them side by side between each chain and the next, one row for each link of the chains. A panel
	## moves with its two chains by the same shares as the middle of the cloth it covers, so wherever the
	## skirt swings, flares or falls back to, its stand-in is there too.
	const CLOTH_LAYER_SKIRT_OUTER: int = 16
	const SASH_OFF_SKIRT: float = 0.13
	const SKIRT_OUTER_SIDES: int = 24
	const SKIRT_PANELS_PER_GAP: int = 3
	## How thick a panel is, as a share of the way in from the skirt to its middle.
	const SKIRT_PANEL_DEPTH: float = 0.5
	## Her legs as cloth meets them, a little slimmer than the skirt's chains keep clear of.
	const LEG_IN_CLOTH_RADIUS: float = 0.3
	## A sleeve's seam: half the width of the pinned strip along the top of her arm. The strip is as
	## wide as her arm, so the cloth lies over her arm and hangs down either side of it. Narrower, and
	## both sides can end up hanging on the same side of her arm, leaving it bare.
	const SLEEVE_SEAM_HALF_WIDTH: float = 0.19
	## The cuff of a sleeve is tethered to her forearm (see MsWaterCloth), this far from her shoulder
	## to her wrist: inside the sleeve, behind the cuff. Without the tether the wide cuff slides back
	## over her elbow or off over her paw when her arm is bent double, and the sleeve comes off her arm.
	const SLEEVE_TETHER_AT: float = 0.74
	## Sleeve cloth built inside her robe, or this close to it, is sewn to the robe.
	const SLEEVE_ROOT_IN_ROBE: float = 0.04
	## A point of a sash end is pinned if at least this much of its weight is on her body and not on its own hanging links.
	const SASH_END_HELD: float = 0.62
	## The robe is one solid shape for every two of its rings, with this many corners to a ring. Above
	## ROBE_WAIST_Y the shapes follow her chest, below it her hips.
	const ROBE_SHAPE_RINGS: int = 2
	const ROBE_SHAPE_SIDES: int = 12
	const ROBE_WAIST_Y: float = -2.3

	## Sleeve rings built less than this share of the way along the sleeve are inside her robe, sewn to
	## it, and are not read for whether her arm is inside them.
	const SLEEVE_RINGS_FROM: float = 0.1

	## A sleeve has come off her arm and is being put back on: `what` says which, for the record, as
	## "sleeve put back on her right arm" (with how long it waited, when it came off again soon after the
	## last time), and `rings` the rings, as built, her arm was outside.
	signal put_back(what: String, rings: PackedInt32Array)

	## Her sleeves and sash ends as simulated cloth; empty when the simulation is off.
	var cloths: Array[MsWaterCloth] = []
	## What puts each sleeve back on her arm if it comes off: her left sleeve's, then her right's.
	var keepers: Array[ClothOnLimb] = []

	var _skeleton: Skeleton3D
	var _bones: MsWaterBones
	var _keep_outs: MsWaterKeepOuts
	var _clothes: MsWaterClothes
	var _robe_on_chest: AnimatableBody3D
	var _robe_on_hips: AnimatableBody3D
	var _skirt_outer_top: AnimatableBody3D
	var _skirt_panels: Array[AnimatableBody3D] = []
	## For each panel: where its middle is as built, which two skirt bones carry it (indices into
	## _skirt_bones), and the second one's share.
	var _skirt_panel_middles: PackedVector3Array = []
	var _skirt_panel_bones: PackedInt32Array = []
	var _skirt_panel_shares: PackedFloat32Array = []
	## Every bone of the skirt's chains, each chain's links in turn; and where each has moved to from
	## its rest pose, as of the chains' last step and the step before.
	var _skirt_bones: PackedInt32Array = []
	var _skirt_moved: Array[Transform3D] = []
	var _skirt_moved_before: Array[Transform3D] = []
	## The rounded rods simulated cloth is kept out of, and the body that holds each, in a fixed order:
	## her left arm then her right, and for each its upper arm, its forearm, its paw and its elbow; then her leg bones.
	var _rods: Array[Capsule] = []
	var _rod_bodies: Array[AnimatableBody3D] = []
	## Her left forearm's bone, then her right's.
	var _forearm_bones: PackedInt32Array = []


	func _init(body: MsWaterBody) -> void:
		_skeleton = body.skeleton
		_bones = body.bones
		_keep_outs = body.keep_outs
		_clothes = body.clothes


	## Swaps each sleeve for simulated cloth, and builds the simple shapes the cloth is kept out of:
	## her robe, and both arms and paws. The robe is a stack of solid slices, so its waist stays a waist:
	## one shape round the whole robe would bulge there and leave no room between it and her arms.
	func start() -> void:
		_keep_outs.place(_clothes.sleeves)
		_robe_on_chest = ClothColliders.body(_skeleton, "ClothRobeOnChest", CLOTH_LAYER_ROBE)
		_robe_on_hips = ClothColliders.body(_skeleton, "ClothRobeOnHips", CLOTH_LAYER_ROBE)
		var rings: Array[Vector4] = _keep_outs.robe.rings
		for top: int in range(0, rings.size() - 1, ROBE_SHAPE_RINGS):
			var bottom: int = mini(top + ROBE_SHAPE_RINGS, rings.size() - 1)
			ClothColliders.add_shape(
				_robe_on_chest if rings[bottom].x >= ROBE_WAIST_Y else _robe_on_hips, ClothColliders.solid(RingedShape.slice_corners(rings[top], rings[bottom], ROBE_SHAPE_SIDES, 0.0)))
		_start_skirt_outer()
		# Each arm is three rods and a ball at its elbow, then come her four leg bones. All cloth is kept
		# out of every forearm, paw and leg; her upper arms and elbows have a layer of their own.
		var layers: PackedInt32Array = []
		for side: BodySide in BodySide.both():
			var arm: Array = _keep_outs.arms[side]
			var upper: Capsule = arm[0]
			var paw: Capsule = arm[2]
			var radii: PackedFloat32Array = [upper.radius, FOREARM_IN_SLEEVE_RADIUS, paw.radius, ELBOW_IN_SLEEVE_RADIUS]
			for part: int in radii.size():
				_rods.append(Capsule.new(Vector3.ZERO, Vector3.ZERO, radii[part]))
				layers.append(CLOTH_LAYER_UPPER_ARMS if part == 0 or part == 3 else CLOTH_LAYER_LIMBS)
			_forearm_bones.append(_bones.find(side.bone("LowerArm")))
		for leg: Capsule in _keep_outs.legs:
			_rods.append(Capsule.new(Vector3.ZERO, Vector3.ZERO, LEG_IN_CLOTH_RADIUS))
			layers.append(CLOTH_LAYER_LIMBS)
		_lay_rods()
		for i: int in _rods.size():
			var shape: CapsuleShape3D = ClothColliders.rod_shape(_rods[i])
			_rod_bodies.append(ClothColliders.body(_skeleton, "ClothRod%d" % i, layers[i]))
			ClothColliders.add_shape(_rod_bodies[i], shape)
		place()
		for side: BodySide in BodySide.both():
			var sleeve: MsWaterCloth = MsWaterCloth.new(
				_bones, _skeleton.get_node("Sleeve" + side.name) as MeshInstance3D, _skeleton.get_node("Sleeve%sOutline" % side.name) as MeshInstance3D,
				"Sleeve", _sleeve_held_by.bind(side), true, "Arm",
				_bones.find(side.bone("LowerArm")), _bones.rest_origin(_bones.find(side.bone("UpperArm"))).lerp(_bones.rest_origin(_bones.find(side.bone("Hand"))), SLEEVE_TETHER_AT))
			sleeve.cloth.collision_mask = CLOTH_LAYER_ROBE | CLOTH_LAYER_LIMBS | CLOTH_LAYER_UPPER_ARMS
			_skeleton.add_child(sleeve)
			cloths.append(sleeve)
			var arm: PackedInt32Array = []
			for bone: String in ["Shoulder", "UpperArm", "LowerArm", "Hand"]:
				arm.append(_bones.find(side.bone(bone)))
			keepers.append(ClothOnLimb.new(
				sleeve, _skeleton.get_node("Sleeve" + side.name) as MeshInstance3D, _bones, arm, SLEEVE_RINGS_FROM, "sleeve", "her %s arm" % side.name.to_lower()))
		# The hanging ends of her sash: pinned where they are tied and where they lie over the sash, loose below.
		for end: String in ["A", "B"]:
			var sash_end: MsWaterCloth = MsWaterCloth.new(
				_bones, _skeleton.get_node("SashEnd" + end) as MeshInstance3D, _skeleton.get_node("SashEnd%sOutline" % end) as MeshInstance3D,
				"BowEnd", func(_built: Vector3, held: float) -> int: return MsWaterCloth.AS_SKINNED if held >= SASH_END_HELD else MsWaterCloth.LOOSE, false)
			sash_end.cloth.collision_mask = CLOTH_LAYER_SKIRT_OUTER | CLOTH_LAYER_LIMBS
			_skeleton.add_child(sash_end)
			cloths.append(sash_end)


	## Moves the robe's and limbs' collision shapes to where her bones are now.
	func place() -> void:
		# The robe's slices above ROBE_WAIST_Y all ride her top bone (Chest), as they rode her ribs when her
		# back had two bones. Since her back bends along six bones they are misplaced at a deep bend or
		# arch: the slices low on her ribs swing with her shoulders. Simulated cloth is off on the stage and
		# no longer kept working (README, "Sleeves and sash ends as simulated cloth"), so this is left as it is.
		_robe_on_chest.transform = _keep_outs.chest_moved
		_robe_on_hips.transform = _keep_outs.hips_moved
		_skirt_outer_top.transform = _keep_outs.hips_moved
		_lay_rods()
		for i: int in _rods.size():
			ClothColliders.place_rod(_rod_bodies[i], _rods[i])


	## Puts a sleeve back on her arm if it has come off (see ClothOnLimb). Called in every physics step,
	## after the cloth's pinned points have been carried.
	func keep_on(delta: float) -> void:
		for keeper: ClothOnLimb in keepers:
			var off: PackedInt32Array = keeper.step(delta)
			if not off.is_empty():
				var again: String = "" if keeper.waited <= ClothOnLimb.OFF_GRACE_SECONDS else " again soon after the last time, after waiting %.1f s" % keeper.waited
				put_back.emit("%s put back on %s%s" % [keeper.garment, keeper.limb, again], off)


	## Notes where the skirt's chains have carried their bones, after the chains have stepped.
	func note_skirt_moved() -> void:
		for i: int in _skirt_bones.size():
			_skirt_moved_before[i] = _skirt_moved[i]
			_skirt_moved[i] = _bones.moved(_skirt_bones[i])


	## Puts the skirt's panels where the chains have the cloth under them. The chains step less often than
	## the physics does, so between two of their steps the panels are moved on evenly: `step_share` is
	## how much of the way from the chains' step before last to their last step the panels should be.
	## Shapes that stood still for a step and then jumped two steps' worth would knock the cloth about.
	func place_skirt_panels(step_share: float) -> void:
		var places: Array[Transform3D] = []
		var turns: Array[Quaternion] = []
		for i: int in _skirt_bones.size():
			places.append(_skirt_moved_before[i].interpolate_with(_skirt_moved[i], step_share))
			turns.append(places[i].basis.get_rotation_quaternion())
		for i: int in _skirt_panels.size():
			var first: int = _skirt_panel_bones[i * 2]
			var second: int = _skirt_panel_bones[i * 2 + 1]
			var share: float = _skirt_panel_shares[i]
			var middle: Vector3 = _skirt_panel_middles[i]
			_skirt_panels[i].transform = Transform3D(Basis(turns[first].slerp(turns[second], share)), (places[first] * middle).lerp(places[second] * middle, share))


	## Builds the skirt as the sash ends meet it (see CLOTH_LAYER_SKIRT_OUTER).
	func _start_skirt_outer() -> void:
		var robe: RingedShape = _keep_outs.robe
		var rings: Array[Vector4] = robe.rings
		_skirt_outer_top = ClothColliders.body(_skeleton, "ClothSkirtOuterTop", CLOTH_LAYER_SKIRT_OUTER)
		for top: int in rings.size() - 1:
			if rings[top + 1].x >= ROBE_WAIST_Y or rings[top].x <= _bones.layout.skirt_top_y:
				continue
			ClothColliders.add_shape(_skirt_outer_top, ClothColliders.solid(RingedShape.slice_corners(rings[top], rings[top + 1], SKIRT_OUTER_SIDES, SASH_OFF_SKIRT)))
		# The chains are numbered round from the front, and every chain has the same number of links.
		var chains: int = 0
		var links: int = 0
		while _skeleton.find_bone("Skirt%d_1" % chains) >= 0:
			chains += 1
		while _skeleton.find_bone("Skirt0_%d" % (links + 1)) >= 0:
			links += 1
		for chain: int in chains:
			for link: int in links:
				_skirt_bones.append(_bones.find("Skirt%d_%d" % [chain, link + 1]))
				_skirt_moved.append(Transform3D.IDENTITY)
		_skirt_moved_before = _skirt_moved.duplicate()
		var hem: float = rings[-1].x
		for chain: int in chains:
			for part: int in SKIRT_PANELS_PER_GAP:
				var angles: PackedFloat32Array = []
				for edge: int in 3:
					angles.append(TAU * (float(chain) + (float(part) + 0.5 * float(edge)) / float(SKIRT_PANELS_PER_GAP)) / float(chains))
				for link: int in links:
					# Each row starts a little above its link, so the rows overlap where the skirt bends.
					var from: float = lerpf(_bones.layout.skirt_top_y, hem, (float(link) - 0.08) / float(links))
					var to: float = lerpf(_bones.layout.skirt_top_y, hem, float(link + 1) / float(links))
					var corners: PackedVector3Array = []
					for height: float in [from, to]:
						var ring: Vector4 = robe.ring_at(height)
						for angle: float in angles:
							corners.append(RingedShape.point_on(ring, angle, SASH_OFF_SKIRT))
							corners.append(Vector3(0.0, height, ring.w).lerp(RingedShape.point_on(ring, angle, 0.0), 1.0 - SKIRT_PANEL_DEPTH))
					var middle: Vector3 = (corners[2] + corners[corners.size() - 4]) * 0.5
					for i: int in corners.size():
						corners[i] -= middle
					var shape: ConvexPolygonShape3D = ClothColliders.solid(corners)
					var panel: AnimatableBody3D = ClothColliders.body(_skeleton, "ClothSkirtPanel%d_%d_%d" % [chain, part, link], CLOTH_LAYER_SKIRT_OUTER)
					ClothColliders.add_shape(panel, shape)
					_skirt_panels.append(panel)
					_skirt_panel_middles.append(middle)
					_skirt_panel_bones.append(chain * links + link)
					_skirt_panel_bones.append(((chain + 1) % chains) * links + link)
					_skirt_panel_shares.append((float(part) + 0.5) / float(SKIRT_PANELS_PER_GAP))
		note_skirt_moved()
		_skirt_moved_before = _skirt_moved.duplicate()
		place_skirt_panels(1.0)


	## What holds a point of a sleeve, given where it is as built. The sleeve's root, built inside her
	## robe, is sewn to the robe at her shoulder and rides her shoulder bone. That bone lifts as she
	## breathes and hunches but does not turn as her arm is raised. A root that turns with her arm holds
	## the whole sleeve to the slant it was built at: with her arm raised its cuff stuck out past her
	## paw and it could not hang. A root on her chest stays behind when her shoulder lifts, and the slack
	## cloth by it snapped from one fold to another with every breath. Every point in the root is held,
	## so no loose cloth starts inside the robe's shape, where it would quiver. Outside the robe a strip
	## along the top of her arm is held to her arm, each point of it by one bone of her arm: held as skinned, the
	## points at her elbow are carried into the middle of the joint when it bends double, the cloth
	## beside them follows, and the sleeve is left on the wrong side of her arm. All the rest is loose:
	## it hangs from the strip, drapes over her forearm and swings. Hold more and the sleeve moves like card.
	func _sleeve_held_by(built: Vector3, _held: float, side: BodySide) -> int:
		if _keep_outs.robe.built_inside(built, SLEEVE_ROOT_IN_ROBE):
			return _bones.find(side.bone("Shoulder"))
		var shoulder: Vector3 = _bones.rest_origin(_bones.find(side.bone("UpperArm")))
		var along: Vector3 = (_bones.rest_origin(_bones.find(side.bone("Hand"))) - shoulder).normalized()
		var off_arm: Vector3 = built - shoulder - along * (built - shoulder).dot(along)
		var above: Vector3 = (Vector3.UP - along * Vector3.UP.dot(along)).normalized()
		var on_strip: bool = off_arm.dot(above) > 0.0 and absf(off_arm.dot(along.cross(above))) < SLEEVE_SEAM_HALF_WIDTH
		# The strip's four innermost points have no weight on her arm and stay as skinned, on her chest.
		# Held by her shoulder bone instead they would lift when she hunches, but in the ring test that
		# let her right sleeve come off her arm after a paw to her far cheek.
		return MsWaterCloth.BY_MAIN_BONE if on_strip else MsWaterCloth.LOOSE


	## Lays the rods along her arms, paws and legs, and the balls at her elbows, as they are now.
	func _lay_rods() -> void:
		var at: int = 0
		var sides: Array[BodySide] = BodySide.both()
		for i: int in sides.size():
			var arm: Array = _keep_outs.arms[sides[i]]
			for part: int in 3:
				var limb: Capsule = arm[part]
				_rods[at].from = limb.from.lerp(limb.to, FOREARM_IN_SLEEVE_FROM) if part == 1 else limb.from
				_rods[at].to = limb.to
				at += 1
			var forearm: int = _forearm_bones[i]
			var elbow: Vector3 = _bones.moved(forearm) * (_bones.rest_origin(forearm) + Vector3.DOWN * ELBOW_UNDER_BONES)
			_rods[at].from = elbow
			_rods[at].to = elbow
			at += 1
		for leg: Capsule in _keep_outs.legs:
			_rods[at].from = leg.from
			_rods[at].to = leg.to
			at += 1


class ClothColliders extends RefCounted:
	## Makes and places the simple solid shapes that simulated cloth is kept out of.
	##
	## Every piece that moves on its own is a body of its own, and a moving kind of body, so the physics
	## knows how fast each is going. Cloth lying against a shape that is merely put in a new place each
	## step is left inside it and thrown out again, every step, for as long as the shape keeps moving.


	## A body for shapes on one physics layer, added under `parent`. It is put in place by its owner in
	## the same physics step, not moved by an animation a step behind.
	static func body(parent: Node, body_name: String, layer: int) -> AnimatableBody3D:
		var made: AnimatableBody3D = AnimatableBody3D.new()
		made.name = body_name
		made.collision_layer = layer
		made.collision_mask = 0
		made.sync_to_physics = false
		parent.add_child(made)
		return made


	static func add_shape(to: AnimatableBody3D, shape: Shape3D) -> void:
		var holder: CollisionShape3D = CollisionShape3D.new()
		holder.shape = shape
		to.add_child(holder)


	## A solid with the given corners.
	static func solid(corners: PackedVector3Array) -> ConvexPolygonShape3D:
		var shape: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		shape.points = corners
		return shape


	## A rounded rod as thick and as long as `rod` is now.
	static func rod_shape(rod: MsWaterKeepOuts.Capsule) -> CapsuleShape3D:
		var shape: CapsuleShape3D = CapsuleShape3D.new()
		shape.radius = rod.radius
		shape.height = rod.from.distance_to(rod.to) + rod.radius * 2.0
		return shape


	## Puts a body that holds a rod where the rod is now.
	static func place_rod(rod_body: AnimatableBody3D, rod: MsWaterKeepOuts.Capsule) -> void:
		var along: Vector3 = rod.to - rod.from
		var up: Vector3 = along.normalized() if along.length() > 1e-4 else Vector3.UP
		var side: Vector3 = up.cross(Vector3.FORWARD).normalized() if absf(up.dot(Vector3.FORWARD)) < 0.95 else up.cross(Vector3.RIGHT).normalized()
		rod_body.transform = Transform3D(Basis(side, up, side.cross(up)), (rod.from + rod.to) * 0.5)
