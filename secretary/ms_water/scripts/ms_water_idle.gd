extends Node

const JsonNumbers = preload("json_numbers.gd")
const MsWater = preload("ms_water.gd")
## Keeps her alive between instructions.
##
## Two layers. Small life runs all the time and is laid over whatever she is doing:
## breathing, blinks and little darts of the eyes. Her idle posture (arms relaxed at her sides,
## now and then a small wiggle from side to side) is a blend that fades out the moment a
## performance starts and drifts back a few seconds after it ends, unless `enabled` is off.
## Ear flicks and tail twitches wait for a quiet moment too, so they never land on a cue.
## None of it changes the channel values a caller reads back. The dice are seeded, so a
## recording made at a fixed frame rate comes out the same every time.

const BREATH_SECONDS: float = 3.8
## How long after a performance she waits before settling, and how long settling and rousing take.
const SETTLE_AFTER_SECONDS: float = 2.5
const SETTLE_SECONDS: float = 1.2
const ROUSE_SECONDS: float = 0.35
const IDLE_DELAYS: Dictionary[String, Vector2] = {
	"blink": Vector2(2.2, 4.5),
	"dart": Vector2(3.0, 7.0),
	"fidget": Vector2(2.5, 6.5),
	"wiggle": Vector2(4.0, 9.0),
}

@export var character: MsWater
@export var random_seed: int = 7
## Keep the tail motion at the tip where there is no room for a full swish.
@export var tail_swishes: bool = true
## A seated performer keeps authored arm positions while her small idle motion continues.
@export var settle_posture: bool = true

## Off holds her exactly as posed: the idle posture stays away until this is on again.
var enabled: bool = true
var fidget_scale: float = 1.0
var performing: bool = false

signal presentation_event(kind: String, fields: Dictionary)

@export var replaying: bool = false
var _recorded_busy: bool = false
var _last_busy: bool = false
var _active: Dictionary[String, Dictionary] = {}
var _dice: RandomNumberGenerator = RandomNumberGenerator.new()
var _seconds: float = 0.0
var _quiet_seconds: float = 0.0
var _settled: float = 0.0


func _ready() -> void:
	if not replaying: start_live_motion()


func start_live_motion() -> void:
	replaying = false
	_dice.seed = random_seed
	_schedule_idle("blink")
	_schedule_idle("dart")
	if character.ears.articulated():
		_schedule_idle("fidget")
	_schedule_idle("wiggle")


## On the physics clock, like everything else that moves her bones (see MsWaterBody._physics_process).
func _physics_process(delta: float) -> void:
	_seconds += delta
	character.body.breath = sin(_seconds * TAU / BREATH_SECONDS)
	var busy: bool = _busy()
	if not replaying and busy != _last_busy:
		_last_busy = busy
		presentation_event.emit("idle_busy", {"busy": busy})
	if busy or not enabled:
		_quiet_seconds = 0.0
		_settled = move_toward(_settled, 0.0, delta / ROUSE_SECONDS)
	else:
		_quiet_seconds += delta
		if _quiet_seconds >= SETTLE_AFTER_SECONDS:
			_settled = move_toward(_settled, 1.0, delta / SETTLE_SECONDS)
	character.body.idle_weight = smoothstep(0.0, 1.0, _settled) if settle_posture else 0.0


func _busy() -> bool:
	return _recorded_busy if replaying else performing


## Node-bound tweens stop with this panel. Schedule the next motion by callback
## so closing the tab does not leave a coroutine awaiting a discarded tween.
func _schedule_idle(track: String) -> void:
	if replaying:
		return
	var delay: Tween = create_tween()
	if fidget_scale == 0.0:
		delay.tween_interval(0.5)
		delay.tween_callback(_schedule_idle.bind(track))
		return
	var limits: Vector2 = IDLE_DELAYS[track]
	var rate: float = maxf(0.15, fidget_scale) if track == "fidget" else 1.0
	delay.tween_interval(_dice.randf_range(limits.x, limits.y) / rate)
	delay.tween_callback(_run_idle.bind(track))


func _run_idle(track: String) -> void:
	if replaying:
		return
	var fields: Dictionary = _idle_fields(track) if fidget_scale > 0.0 else {}
	if fields.is_empty():
		_schedule_idle(track)
	else:
		_animate(fields).finished.connect(_schedule_idle.bind(track), CONNECT_ONE_SHOT)


func _idle_fields(track: String) -> Dictionary:
	match track:
		"blink":
			return {"motion": "blink"}
		"dart":
			var away: Vector2 = Vector2(_dice.randf_range(-0.3, 0.3), _dice.randf_range(-0.15, 0.2)) * fidget_scale
			return {"motion": "dart", "x": away.x, "y": away.y, "hold": _dice.randf_range(0.25, 0.7)}
		"fidget":
			var choice: float = _dice.randf()
			if _busy():
				return {}
			var motion: String = "whiskers"
			if choice < 0.45: motion = "tail_twitch"
			elif choice < 0.6 and tail_swishes: motion = "tail_swish"
			elif choice < 0.8: motion = "ear_left" if _dice.randf() < 0.5 else "ear_right"
			return {"motion": motion}
		"wiggle":
			if _settled >= 1.0 and not _busy():
				return {"motion": "wiggle", "scale": fidget_scale}
	return {}


func _animate(fields: Dictionary) -> Tween:
	var motion: String = fields["motion"]
	var tween: Tween = _motion(motion, fields)
	_active[motion] = {"fields": fields, "at": _seconds}
	tween.finished.connect(func() -> void: _active.erase(motion), CONNECT_ONE_SHOT)
	presentation_event.emit("idle_motion", fields)
	return tween


func _motion(motion: String, fields: Dictionary) -> Tween:
	match motion:
		"blink": return character.face.blink_once()
		"tail_twitch": return character.body.tail.play("twitch")
		"tail_swish": return character.body.tail.play("swish")
		"ear_left", "ear_right": return character.ears.twitch(motion == "ear_left")
		"whiskers": return character.whiskers.twitch()
		"dart":
			var tween: Tween = create_tween()
			var x: float = fields["x"]
			var y: float = fields["y"]
			var hold: float = fields["hold"]
			var away: Vector2 = Vector2(x, y)
			tween.tween_property(character.face, ^"gaze_dart", away, 0.06)
			tween.tween_interval(hold)
			tween.tween_property(character.face, ^"gaze_dart", Vector2.ZERO, 0.08)
			return tween
		"wiggle":
			var tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS).set_trans(Tween.TRANS_SINE)
			var scale: float = fields["scale"]
			for lean: float in [0.55, -0.55, 0.35, 0.0]:
				tween.tween_property(character.body, ^"idle_sway", lean * scale, 0.6)
			return tween
	return null


func recording_state() -> Dictionary:
	var ongoing: Array[Dictionary] = []
	for item: Dictionary in _active.values():
		var source: Dictionary = item["fields"]
		var fields: Dictionary = source.duplicate()
		var started: float = item["at"]
		fields["elapsed"] = _seconds - started
		ongoing.append(fields)
	return {"seconds": _seconds, "quiet": _quiet_seconds, "settled": _settled,
		"enabled": enabled, "busy": _busy(), "ongoing": ongoing}


func restore_recorded_state(state: Dictionary) -> void:
	replaying = true
	_seconds = state["seconds"]
	_quiet_seconds = state["quiet"]
	_settled = state["settled"]
	enabled = state["enabled"]
	_recorded_busy = state["busy"]
	for fields: Dictionary in state["ongoing"]: replay_motion(fields)


func replay_busy(busy: bool) -> void:
	_recorded_busy = busy


func replay_motion(fields: Dictionary) -> void:
	var motion: String = fields["motion"]
	var elapsed: float = fields.get("elapsed", 0.0)
	var tween: Tween = _motion(motion, fields)
	if elapsed > 0.0: tween.custom_step(elapsed)


static func valid_motion(fields: Dictionary) -> bool:
	match fields.get("motion"):
		"blink", "tail_twitch", "tail_swish", "ear_left", "ear_right", "whiskers": return true
		"dart":
			return is_finite(JsonNumbers.number(fields.get("x"), NAN)) and is_finite(JsonNumbers.number(fields.get("y"), NAN)) \
				and JsonNumbers.number(fields.get("hold"), -1.0) >= 0.0 and JsonNumbers.number(fields.get("hold"), 2.0) <= 1.0
		"wiggle": return JsonNumbers.number(fields.get("scale"), -1.0) >= 0.0 and JsonNumbers.number(fields.get("scale"), 2.0) <= 1.0
	return false
