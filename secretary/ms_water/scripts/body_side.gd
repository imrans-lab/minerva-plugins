extends RefCounted

class BodySide extends RefCounted:
	## One side of a character's body: her own left or her own right.
	##
	## Her own left is model +X, and is on the right of the screen when she faces you. Everything that
	## is made once and used for both sides (an arm, a leg, a sleeve) is told which side it is with one
	## of these: it names the side's bones, mirrors turns, and says which side of the screen it is on.

	## How this side's bones are named: "Left" or "Right", as in "LeftHand".
	var name: String
	## 1 for her left and -1 for her right: a turn about a model-space axis is mirrored by multiplying by this.
	var mirror: float
	## The side of the screen this side is on when she faces you: "left" or "right".
	var screen: String

	static var _both: Array[BodySide] = []


	func _init(p_name: String, p_mirror: float, p_screen: String) -> void:
		name = p_name
		mirror = p_mirror
		screen = p_screen


	## Her left, then her right. There is only ever one of each, so they can be compared and used as keys.
	static func both() -> Array[BodySide]:
		if _both.is_empty():
			_both = [BodySide.new("Left", 1.0, "right"), BodySide.new("Right", -1.0, "left")]
		return _both


	static func left() -> BodySide:
		return both()[0]


	static func right() -> BodySide:
		return both()[1]


	## The side seen on the "left" or "right" of the screen.
	static func on_screen(screen_side: String) -> BodySide:
		assert(screen_side in ["left", "right"], "a screen side is \"left\" or \"right\", not " + screen_side)
		return right() if screen_side == "left" else left()


	func other() -> BodySide:
		return right() if self == left() else left()


	## The name of one of this side's bones, e.g. bone("UpperArm").
	func bone(part: String) -> String:
		return name + part
