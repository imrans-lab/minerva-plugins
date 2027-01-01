extends RefCounted

class Gait extends RefCounted:
	## A walk on two legs from one place on the floor to another, planned as whole steps: where each foot
	## is put down, when it lifts and lands, the path it takes through the air, and where the body is
	## carried over the feet. It knows nothing about who is walking: her measurements and her paces come
	## in as a Stride, and her bones are posed from the Samples it gives (MsWaterWalk does that for Ms Water).
	##
	## Places are on the floor as Vector2(x, z), Z toward the front; headings are radians about the
	## upright, 0 facing +Z and positive toward +X. Feet are indexed 0 for the character's left (+X when
	## facing front) and 1 for the right.
	##
	## How it is built. The body's place and heading at each landing ("poses") are planned first: turn
	## on the spot toward where it is going, walk there along a line or a shallow curve, turn to the heading asked
	## for, and one last step to bring the feet together. Every step puts one foot down beside the next
	## pose, at that foot's own offset from the body, so the feet never cross; the first foot is the one
	## on the side the body is turning or moving to. A planted foot does not move until it lifts. The body
	## is carried through the middle of each pair of footprints, so it passes over each planted foot
	## halfway through its step, and it starts and stops at rest. A short move (no further than one
	## stride) is a few side or back steps toward the place, turning as it goes, without first turning to face it.

	## The steps of one walk at one pace, in the walker's own measurements.
	class Stride:
		## The furthest one foot travels in one step.
		var length: float
		## How long one step takes, and the part of it at each end in which both feet are down.
		var seconds: float
		var both_down: float = 0.12
		## The most the body turns in one step, in radians; and the most it moves sideways in one step of a short
		## move, so that the trailing foot, closing up, stays clear of the leading one.
		var turn: float = deg_to_rad(45.0)
		var side_step: float
		## How much further out to its own side each foot is put down while walking than it stands, so the
		## swinging paw passes the other leg with room; the last two steps put the feet back as they stood.
		var widen: float = 0.0
		## How high a foot is lifted in a full step; a small step lifts it less, but never below `lift_least` of that.
		var lift: float
		var lift_least: float = 0.35
		## Hip to ankle when the leg is straight, and how much of that a leg may reach when walking: from these the
		## body is lowered by just enough that both feet reach the floor when they are apart.
		var leg: float
		var reach: float = 0.97
		## The body is also lowered this much more at each step's ends than in its middle, a little rise and fall.
		var bob: float
		## A calibrated hip drop at mid-stance. A negative value uses the default reach-derived height.
		var mid_drop: float = -1.0
		## Seconds over which the walk eases in from standing and back out to it.
		var ease_seconds: float = 0.25
		## Optional peak lateral offset from the straight line, in the direction 90 degrees from travel.
		var curve_offset: float = 0.0

		func _init(p_length: float, p_seconds: float, p_lift: float, p_leg: float, p_side_step: float, p_bob: float) -> void:
			length = p_length
			seconds = p_seconds
			lift = p_lift
			leg = p_leg
			side_step = p_side_step
			bob = p_bob


	## A place on the floor and a heading: where the body is, or where a foot is put down.
	class Footing:
		var place: Vector2
		var heading: float

		func _init(p_place: Vector2, p_heading: float) -> void:
			place = p_place
			heading = p_heading

		## A point given in this footing's own frame (x to its left as it faces, y to its front), on the floor.
		func carry(offset: Vector2) -> Vector2:
			return place + Vector2(offset.x * cos(heading) + offset.y * sin(heading), -offset.x * sin(heading) + offset.y * cos(heading))

		## The other way: a point on the floor in this footing's own frame.
		func local(point: Vector2) -> Vector2:
			var d: Vector2 = point - place
			return Vector2(d.x * cos(heading) - d.y * sin(heading), d.x * sin(heading) + d.y * cos(heading))


	## Where everything is at one moment of the walk.
	class Sample:
		var body: Footing
		## Per foot (0 the walker's left, 1 its right): where it is over the floor, how high it is lifted, and how
		## far through its swing it is as 0 on the floor to 1 at the top of a full step (for pointing toes).
		var feet: Array[Footing] = []
		var lift: PackedFloat32Array = [0.0, 0.0]
		var swing: PackedFloat32Array = [0.0, 0.0]
		## How far the body is lowered, and how far it sways toward the foot it stands on: 1 toward its
		## left foot, -1 toward its right.
		var drop: float = 0.0
		var sway: float = 0.0
		## 0 standing as before the walk, 1 walking: blends the walk in and out at its ends.
		var weight: float = 0.0


	## One step: which foot moves, from where to where, and the body's pose once it is down.
	class Step:
		var foot: int
		var from: Footing
		var to: Footing
		var travel: float


	var _stride: Stride
	var _steps: Array[Step] = []
	## The body at the start and at each step's end, and how low it is at those moments.
	var _keys: Array[Footing] = []
	var _key_drops: PackedFloat32Array = []
	var _start_feet: Array[Footing] = []
	## Per foot, the offset from the body it is put down at, in the body's frame.
	var _offsets: PackedVector2Array = []
	## The body's pose at each step's landing (see _poses).
	var _landings: Array[Footing] = []


	## Plans a walk from `body` with its feet where they are (`feet`, the walker's left first) to `place`,
	## ending with the heading `heading`. The feet keep the offsets from the body they have now.
	static func plan(body: Footing, feet: Array[Footing], place: Vector2, heading: float, stride: Stride) -> Gait:
		var gait: Gait = Gait.new()
		gait._stride = stride
		gait._start_feet = feet
		for foot: Footing in feet:
			gait._offsets.append(body.local(foot.place))
		var poses: Array[Footing] = _poses(body, place, heading, stride)
		gait._landings = poses
		# The first foot to move is the one on the side the body turns or moves toward.
		var first: int = 0
		if not poses.is_empty():
			var turn: float = poses[0].heading - body.heading
			var sideways: float = body.local(poses[0].place).x
			if absf(turn) > 1e-3:
				first = 0 if turn > 0.0 else 1
			elif absf(sideways) > 1e-3:
				first = 0 if sideways > 0.0 else 1
		var where: Array[Footing] = [feet[0], feet[1]]
		var foot: int = first
		for i: int in poses.size():
			var pose: Footing = poses[i]
			var step: Step = Step.new()
			step.foot = foot
			step.from = where[foot]
			var offset: Vector2 = gait._offsets[foot]
			if i < poses.size() - 2:
				offset.x += stride.widen * (1.0 if foot == 0 else -1.0)
			step.to = Footing.new(pose.carry(offset), pose.heading)
			step.travel = step.from.place.distance_to(step.to.place)
			gait._steps.append(step)
			where[foot] = step.to
			foot = 1 - foot
		# The body is carried through the middle of each pair of footprints.
		# Standing, the knees are already a little bent (see sample), so the legs can reach as the body moves off.
		gait._keys.append(body)
		gait._key_drops.append(_lowered_for(0.0, stride))
		var before: Footing = body
		for i: int in poses.size():
			var middle: Footing = Footing.new((before.place + poses[i].place) * 0.5, (before.heading + poses[i].heading) * 0.5)
			gait._keys.append(middle if i < poses.size() - 1 else poses[i])
			# Lowered at each landing by enough that both legs reach: each foot is half the distance between the poses away.
			var apart: float = before.place.distance_to(poses[i].place) * 0.5
			gait._key_drops.append(_lowered_for(0.0, stride) if i == poses.size() - 1 else stride.bob + _lowered_for(apart, stride))
			before = poses[i]
		return gait


	## How long the whole walk takes: its steps, and easing in from standing before them and out after.
	func seconds() -> float:
		return float(_steps.size()) * _stride.seconds + 2.0 * _stride.ease_seconds


	func step_count() -> int:
		return _steps.size()


	## The step under way at `time` (the first, before it starts), and when it lands, in seconds into the walk.
	func step_at(time: float) -> int:
		return clampi(floori((time - _stride.ease_seconds) / _stride.seconds), 0, maxi(_steps.size() - 1, 0))


	func footfall(index: int) -> float:
		return _stride.ease_seconds + float(index + 1) * _stride.seconds


	## Ends the walk after step `index`: the steps after it are replaced by the other foot stepping beside the
	## one that landed, at its own offset, and then (if that one was put down widened) the landed foot set at its
	## own offset too, the body coming to rest over them at that step's landing pose, as a walk's own end does.
	## Call it once step `index` has landed, before the next foot lifts: the steps so far are unchanged.
	func close_after(index: int) -> void:
		var pose: Footing = _landings[index]
		var where: Array[Footing] = [_start_feet[0], _start_feet[1]]
		for i: int in index + 1:
			where[_steps[i].foot] = _steps[i].to
		_steps.resize(index + 1)
		_landings.resize(index + 1)
		_keys.resize(index + 2)
		_key_drops.resize(index + 2)
		var landed: int = _steps[index].foot
		for foot: int in [1 - landed, landed]:
			var to: Footing = Footing.new(pose.carry(_offsets[foot]), pose.heading)
			if foot == landed and to.place.distance_to(where[foot].place) < 1e-3:
				continue
			var step: Step = Step.new()
			step.foot = foot
			step.from = where[foot]
			step.to = to
			step.travel = step.from.place.distance_to(to.place)
			_steps.append(step)
			_landings.append(pose)
			_keys.append(pose)
			_key_drops.append(_stride.bob + _lowered_for(0.0, _stride))
		_key_drops[_key_drops.size() - 1] = _lowered_for(0.0, _stride)


	## Where the body and both feet are `time` seconds into the walk.
	func sample(time: float) -> Sample:
		var out: Sample = Sample.new()
		var total: float = seconds()
		time = clampf(time, 0.0, total)
		out.weight = smoothstep(0.0, _stride.ease_seconds, time) * smoothstep(0.0, _stride.ease_seconds, total - time)
		out.feet = [_start_feet[0], _start_feet[1]]
		# Before the first step and after the last the walk eases in and out with both feet down, so no
		# foot is ever in the air while the walk and her standing pose are blended: only her knees soften.
		var stepping: float = time - _stride.ease_seconds
		if _steps.is_empty() or stepping <= 0.0 or stepping >= float(_steps.size()) * _stride.seconds:
			var after: bool = not _steps.is_empty() and stepping > 0.0
			if after:
				for step: Step in _steps:
					out.feet[step.foot] = step.to
			out.body = _keys[_keys.size() - 1] if after else _keys[0]
			# Squared: a nearly straight knee bends a long way for a little drop, so the drop starts and ends gently.
			var standing_drop: float = _lowered_for(0.0, _stride)
			if _stride.mid_drop >= 0.0:
				standing_drop = maxf(standing_drop, _stride.mid_drop + _stride.bob)
			out.drop = standing_drop * out.weight * out.weight
			return out
		var at: int = mini(int(stepping / _stride.seconds), _steps.size() - 1)
		var within: float = clampf(stepping / _stride.seconds - float(at), 0.0, 1.0)
		out.body = _body_at(at, within)
		# The body is lowest at each landing and highest halfway through a step, when it is over the planted foot.
		var rise: float = 0.5 + 0.5 * cos(TAU * within)
		out.drop = lerpf(_lowered_for(0.0, _stride), _key_drops[at] if within < 0.5 else _key_drops[at + 1], rise)
		# The body sways over the foot that stays down in this step.
		var standing_foot: int = 1 - _steps[at].foot
		out.sway = (1.0 if standing_foot == 0 else -1.0) * sin(PI * within) * clampf(_steps[at].travel / _stride.length, 0.3, 1.0)
		for i: int in _steps.size():
			var step: Step = _steps[i]
			if i < at:
				out.feet[step.foot] = step.to
			elif i == at:
				var swing: float = clampf((within - _stride.both_down) / (1.0 - 2.0 * _stride.both_down), 0.0, 1.0)
				# Minimum-jerk easing: the foot leaves the floor and lands with no speed at all.
				var eased: float = swing * swing * swing * (10.0 - 15.0 * swing + 6.0 * swing * swing)
				out.feet[step.foot] = Footing.new(step.from.place.lerp(step.to.place, eased), lerpf(step.from.heading, step.to.heading, eased))
				var height: float = sin(PI * swing)
				out.swing[step.foot] = height * height
				out.lift[step.foot] = _stride.lift * clampf(step.travel / _stride.length, _stride.lift_least, 1.0) * height * height
		if _stride.mid_drop >= 0.0:
			out.drop = _stride.mid_drop + _stride.bob * rise
			for foot: int in out.feet.size():
				# Keep the chosen ankle targets reachable through the rise, including on the curved aisle.
				var apart: float = out.body.carry(_offsets[foot]).distance_to(out.feet[foot].place)
				out.drop = maxf(out.drop, _lowered_for(apart, _stride) - out.lift[foot])
		return out


	## The body during step `at`, `within` of the way through it: a smooth curve through the keys, at rest at both ends.
	func _body_at(at: int, within: float) -> Footing:
		var a: Footing = _keys[at]
		var b: Footing = _keys[at + 1]
		var before: Footing = _keys[at - 1] if at > 0 else null
		var after: Footing = _keys[at + 2] if at + 2 < _keys.size() else null
		var start_rate: Vector3 = Vector3.ZERO if before == null else _difference(before, b) * 0.5
		var end_rate: Vector3 = Vector3.ZERO if after == null else _difference(a, after) * 0.5
		var t: float = within
		var h00: float = 2.0 * t * t * t - 3.0 * t * t + 1.0
		var h10: float = t * t * t - 2.0 * t * t + t
		var h01: float = -2.0 * t * t * t + 3.0 * t * t
		var h11: float = t * t * t - t * t
		var from: Vector3 = Vector3(a.place.x, a.place.y, a.heading)
		var to: Vector3 = Vector3(b.place.x, b.place.y, b.heading)
		var point: Vector3 = from * h00 + start_rate * h10 + to * h01 + end_rate * h11
		return Footing.new(Vector2(point.x, point.y), point.z)


	static func _difference(a: Footing, b: Footing) -> Vector3:
		return Vector3(b.place.x - a.place.x, b.place.y - a.place.y, b.heading - a.heading)


	## How far the body must come down for a leg to reach a foot `apart` away across the floor.
	static func _lowered_for(apart: float, stride: Stride) -> float:
		var most: float = stride.leg * stride.reach
		return stride.leg - sqrt(maxf(most * most - apart * apart, 0.0))


	## The body's pose at each landing, the last one repeated for the step that brings the feet together.
	static func _poses(body: Footing, place: Vector2, heading: float, stride: Stride) -> Array[Footing]:
		var poses: Array[Footing] = []
		var distance: float = body.place.distance_to(place)
		var half_step: float = stride.length * 0.5
		var facing: float = body.heading
		if distance > stride.length:
			# Turn to face the way, walk, then turn to the heading asked for.
			var travel: Vector2 = place - body.place
			var way: float = facing + wrapf(atan2(travel.x, travel.y) - facing, -PI, PI)
			_turn(poses, body.place, facing, way, stride)
			var count: int = ceili(distance / half_step - 1e-4)
			var lateral: Vector2 = Vector2(-travel.y, travel.x) * (stride.curve_offset / distance)
			for i: int in range(1, count + 1):
				var along: float = float(i) / float(count)
				var landing: Vector2 = body.place.lerp(place, along)
				var landing_heading: float = way
				if stride.curve_offset != 0.0 and i < count:
					# Start and end on the authored lane, with a straight tangent at both ends.
					var arc: float = sin(PI * along)
					landing += lateral * arc * arc
					var tangent: Vector2 = travel + lateral * (PI * sin(TAU * along))
					landing_heading += wrapf(atan2(tangent.x, tangent.y) - way, -PI, PI)
				poses.append(Footing.new(landing, landing_heading))
			facing = way
			_turn(poses, place, facing, facing + wrapf(heading - facing, -PI, PI), stride)
		elif distance > 1e-3 or absf(wrapf(heading - facing, -PI, PI)) > 1e-3:
			# A short move: step toward the place as it is, turning on the way.
			var to_heading: float = facing + wrapf(heading - facing, -PI, PI)
			var move: Vector2 = body.local(place)
			var count: int = maxi(maxi(ceili(absf(move.y) / half_step - 1e-4), ceili(absf(move.x) / stride.side_step - 1e-4)), ceili(absf(to_heading - facing) / stride.turn - 1e-4))
			for i: int in range(1, count + 1):
				poses.append(Footing.new(body.place.lerp(place, float(i) / float(count)), lerpf(facing, to_heading, float(i) / float(count))))
		if not poses.is_empty():
			poses.append(poses[poses.size() - 1])
		return poses


	## Adds the poses of turning on the spot at `place` from one heading to another, in equal steps.
	static func _turn(poses: Array[Footing], place: Vector2, from: float, to: float, stride: Stride) -> void:
		var count: int = ceili(absf(to - from) / stride.turn - 1e-4)
		for i: int in range(1, count + 1):
			poses.append(Footing.new(place, lerpf(from, to, float(i) / float(count))))
