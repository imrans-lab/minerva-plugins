extends Node3D

const MsWaterBody = preload("body_mechanics.gd").MsWaterBody
const MsWaterEars = preload("ms_water_ears.gd")
const MsWaterFace = preload("ms_water_face.gd")
const MsWaterWhiskers = preload("ms_water_whiskers.gd")
## The whole character. Everything that drives her finds her controls here.

const DEFAULT_TEACHER_ID: String = "ms_water"
const DEFAULT_TEACHING_ROLE: String = "Ms Water, a warm cat teacher"

@export var face: MsWaterFace
@export var ears: MsWaterEars
@export var whiskers: MsWaterWhiskers
@export var body: MsWaterBody
@export var teaching_role: String = DEFAULT_TEACHING_ROLE
var teacher_id: String = DEFAULT_TEACHER_ID
var carry_lesson_pointer: bool = true
