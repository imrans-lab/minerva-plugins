extends Control

const MsWater = preload("scripts/ms_water.gd")
const MsWaterIdle = preload("scripts/ms_water_idle.gd")

const IDLE_INTERVAL: float = 1.0 / 15.0
const PERFORMANCE_INTERVAL: float = 1.0 / 30.0
const MINIMIZED_POLL_INTERVAL: float = 0.2

@onready var _viewport: SubViewport = $Viewport
@onready var _stage: Node3D = $Viewport/Stage
@onready var _character: MsWater = $Viewport/Stage/MsWater
@onready var _idle: MsWaterIdle = $Viewport/Stage/Idle
@onready var _image: TextureRect = $Frame/Square/Image
@onready var _clock: Timer = $Clock

var _suspended: bool = true
var _draw_interval: float = IDLE_INTERVAL


func _ready() -> void:
	_character.body.idle_preview_interval = IDLE_INTERVAL
	_image.texture = _viewport.get_texture()
	_sync_visibility()


## A deliberate gesture or performance uses the full solver and a faster display clock.
func set_performing(performing: bool) -> void:
	_draw_interval = PERFORMANCE_INTERVAL if performing else IDLE_INTERVAL
	_character.body.idle_preview_interval = 0.0 if performing else IDLE_INTERVAL
	_idle.performing = performing
	if not _suspended:
		_clock.start(_draw_interval)


func _sync_visibility() -> void:
	if is_visible_in_tree():
		_clock.start(_draw_interval)
		_draw_frame()
	else:
		_clock.stop()
		_suspend()


func _draw_frame() -> void:
	if get_window().mode == Window.MODE_MINIMIZED:
		_suspend()
		if _clock.wait_time != MINIMIZED_POLL_INTERVAL:
			_clock.start(MINIMIZED_POLL_INTERVAL)
		return
	if _suspended:
		_suspended = false
		_stage.process_mode = Node.PROCESS_MODE_INHERIT
	if _clock.wait_time != _draw_interval:
		_clock.start(_draw_interval)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _suspend() -> void:
	_suspended = true
	_stage.process_mode = Node.PROCESS_MODE_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready():
		_sync_visibility()
