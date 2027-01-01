extends Node3D
## Shows a PoseBody as solid sticks and balls, in the colours OpenPose uses: they tell
## left from right, for a person as well as for the picture generator.

const PoseBody = preload("pose_body.gd")
const PoseFigure = preload("pose_figure.gd")

const THICKNESS: float = 0.026
const BALL: float = 0.032
const GREY: Color = Color("8a8a92")
## In the order in which OpenPose names its joints and draws its limbs.
const COLORS: Array[Color] = [Color8(255, 0, 0), Color8(255, 85, 0), Color8(255, 170, 0),
	Color8(255, 255, 0), Color8(170, 255, 0), Color8(85, 255, 0), Color8(0, 255, 0),
	Color8(0, 255, 85), Color8(0, 255, 170), Color8(0, 255, 255), Color8(0, 170, 255),
	Color8(0, 85, 255), Color8(0, 0, 255), Color8(85, 0, 255), Color8(170, 0, 255),
	Color8(255, 0, 255), Color8(255, 0, 170), Color8(255, 0, 85)]
const LIMBS: Array[Vector2i] = [Vector2i(1, 2), Vector2i(1, 5), Vector2i(2, 3), Vector2i(3, 4),
	Vector2i(5, 6), Vector2i(6, 7), Vector2i(1, 8), Vector2i(8, 9), Vector2i(9, 10),
	Vector2i(1, 11), Vector2i(11, 12), Vector2i(12, 13), Vector2i(1, 0), Vector2i(0, 14),
	Vector2i(14, 16), Vector2i(0, 15), Vector2i(15, 17)]
const FIRST_OF_FACE: int = 13

var _balls: Array[MeshInstance3D] = []
var _sticks: Array[MeshInstance3D] = []
var _skull: MeshInstance3D = null
var _feet: Array[MeshInstance3D] = []


func _ready() -> void:
	for i: int in COLORS.size():
		_balls.append(_add(COLORS[i]))
	for i: int in LIMBS.size():
		_sticks.append(_add(Color(COLORS[i] * 0.75, 1.0)))
	_skull = _add(GREY)
	for _i: int in 2:
		_feet.append(_add(GREY))


## The 18 joints of OpenPose.
static func joints_of(body: PoseBody) -> PackedVector3Array:
	var joints := PackedVector3Array([body.on_head(PoseBody.NOSE), body.neck()])
	for limb: int in 4:
		joints.append_array([body.root(limb), body.middles[limb], body.ends[limb]])
	joints.append_array([body.on_head(PoseBody.EYE, -1.0), body.on_head(PoseBody.EYE),
		body.on_head(PoseBody.EAR, -1.0), body.on_head(PoseBody.EAR)])
	return joints


## Joints of the face that a camera in the direction `viewer` does not see.
static func unseen_of(body: PoseBody, viewer: Vector3) -> Array[int]:
	var unseen: Array[int] = []
	var here := body.head.inverse() * viewer.normalized()
	if here.z < -0.2:
		unseen.append(0)
	for i: int in 2:
		var side := -1.0 if i == 0 else 1.0
		if here.dot(Vector3(0.45 * side, 0.0, 0.9)) < 0.0:
			unseen.append(14 + i)
		if here.x * side < -0.35:
			unseen.append(16 + i)
	return unseen


func show_body(body: PoseBody) -> void:
	var joints := joints_of(body)
	for i: int in joints.size():
		_balls[i].transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * BALL * (0.45 if i == 0 or i > FIRST_OF_FACE else 1.0)), joints[i])
	for i: int in LIMBS.size():
		_lay(_sticks[i], joints[LIMBS[i].x], joints[LIMBS[i].y], THICKNESS * (0.35 if i >= FIRST_OF_FACE else 1.0))
	_skull.transform = Transform3D(body.head.scaled_local(Vector3(0.075, 0.115, 0.085)), body.on_head(Vector3(0.0, 0.165, 0.0)))
	for i: int in 2:
		# A foot follows its shin, so that one sees which way it stands.
		var limb := i + 2
		var shin := (body.middles[limb] - body.ends[limb]).normalized()
		var ahead := (Vector3.BACK + Vector3.UP * maxf(-shin.z, 0.0)).slide(shin)
		if ahead.length() < 0.1:
			ahead = Vector3.DOWN.slide(shin)
		var sole := body.ends[limb] - shin * 0.05
		if body.ends[limb].y < PoseBody.STANDS:
			ahead = Vector3.BACK # Flat on the floor.
			sole = body.ends[limb] + Vector3.DOWN * 0.045
		_lay(_feet[i], sole - ahead.normalized() * 0.04, sole + ahead.normalized() * 0.15, 0.03)


func _add(color: Color) -> MeshInstance3D:
	var shown := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	var look := StandardMaterial3D.new()
	look.albedo_color = color
	look.roughness = 0.7
	ball.material = look
	shown.mesh = ball
	add_child(shown)
	return shown


## Stretches a ball from one place to the other.
static func _lay(stick: MeshInstance3D, from: Vector3, to: Vector3, thickness: float) -> void:
	var way := to - from
	var along := way.normalized()
	var across := along.cross(Vector3.RIGHT if absf(along.x) < 0.8 else Vector3.UP).normalized()
	stick.transform = Transform3D(Basis(across * thickness, along * way.length() * 0.5, across.cross(along) * -thickness), (from + to) * 0.5)
