extends RefCounted
## Poses to start from. Each says where hips, hands and feet are, in metres, and how far
## the chest leans; the limbs follow. The person faces +Z, and the right side is at -X.

const PoseBody = preload("pose_body.gd")
const PoseStarts = preload("pose_starts.gd")

const NAMES: Array[String] = ["Standing", "Arms out", "Waving", "Pointing", "Reaching up", "Hands on hips",
	"Walking", "Running", "Sword stance", "Sitting", "Crouching", "Kneeling"]
## hips; chest forward, sideways, twist; head up or down, turned; right and left hand; the
## sides to which the elbows point; right and left foot.
const POSES: Dictionary = {
	"Arms out": [Vector3(0, .93, 0), Vector3.ZERO, Vector2.ZERO, [Vector3(-.73, 1.42, .02), Vector3(.73, 1.42, .02)],
		[Vector3.FORWARD, Vector3.FORWARD], [Vector3(-.12, .08, 0), Vector3(.12, .08, 0)]],
	"Waving": [Vector3(0, .93, 0), Vector3.ZERO, Vector2(0, .1), [Vector3(-.27, .93, .06), Vector3(.52, 1.68, .1)],
		[Vector3.FORWARD, Vector3(.6, -1, 0)], [Vector3(-.12, .08, 0), Vector3(.12, .08, 0)]],
	"Pointing": [Vector3(0, .93, 0), Vector3(.05, 0, .3), Vector2(0, -.1), [Vector3(-.2, 1.42, .67), Vector3(.27, .93, -.02)],
		[Vector3(-.5, -1, 0), Vector3.FORWARD], [Vector3(-.12, .08, .12), Vector3(.13, .08, -.1)]],
	"Reaching up": [Vector3(0, .93, 0), Vector3(-.1, 0, 0), Vector2(-.5, 0), [Vector3(-.2, 1.95, .12), Vector3(.2, 1.95, .12)],
		[Vector3(-1, 0, 0), Vector3(1, 0, 0)], [Vector3(-.12, .08, 0), Vector3(.12, .08, 0)]],
	"Hands on hips": [Vector3(0, .93, 0), Vector3.ZERO, Vector2.ZERO, [Vector3(-.16, 1.0, .06), Vector3(.16, 1.0, .06)],
		[Vector3(-1, 0, -.2), Vector3(1, 0, -.2)], [Vector3(-.17, .08, 0), Vector3(.17, .08, 0)]],
	"Walking": [Vector3(0, .9, 0), Vector3(.06, 0, .15), Vector2.ZERO, [Vector3(-.24, 1.0, -.2), Vector3(.22, 1.05, .3)],
		[Vector3.FORWARD, Vector3.FORWARD], [Vector3(-.09, .08, .32), Vector3(.09, .14, -.38)]],
	"Running": [Vector3(0, .9, 0), Vector3(.3, 0, .35), Vector2(-.25, 0), [Vector3(-.27, 1.12, -.12), Vector3(.14, 1.32, .47)],
		[Vector3.FORWARD, Vector3.DOWN], [Vector3(-.09, .42, .3), Vector3(.09, .4, -.52)]],
	"Sword stance": [Vector3(0, .78, 0), Vector3(.12, 0, -.45), Vector2(0, .4), [Vector3(-.05, 1.2, .42), Vector3(.04, 1.12, .38)],
		[Vector3(-1, -.6, 0), Vector3(1, -.6, 0)], [Vector3(-.22, .08, .3), Vector3(.24, .08, -.3)]],
	"Sitting": [Vector3(0, .5, 0), Vector3(.05, 0, 0), Vector2.ZERO, [Vector3(-.12, .62, .36), Vector3(.12, .62, .36)],
		[Vector3(-.6, -.3, -1), Vector3(.6, -.3, -1)], [Vector3(-.12, .08, .44), Vector3(.12, .08, .44)]],
	"Crouching": [Vector3(0, .32, -.12), Vector3(.6, 0, 0), Vector2(-.45, 0), [Vector3(-.14, .42, .5), Vector3(.14, .42, .5)],
		[Vector3(-1, -.5, 0), Vector3(1, -.5, 0)], [Vector3(-.14, .08, 0), Vector3(.14, .08, 0)]],
	"Kneeling": [Vector3(0, .5, 0), Vector3(.05, 0, 0), Vector2.ZERO, [Vector3(-.13, .62, .34), Vector3(.24, .55, .08)],
		[Vector3(-.6, -.3, -1), Vector3.FORWARD], [Vector3(-.11, .08, .42), Vector3(.1, .08, -.4)]]}


static func make(start: String) -> PoseBody:
	var body := PoseBody.new()
	if start in POSES:
		var pose: Array = POSES[start]
		body.set_up(pose[0], pose[1], pose[2], pose[3], pose[4], pose[5])
	return body
