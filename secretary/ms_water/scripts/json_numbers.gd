extends RefCounted
## Godot's JSON reader represents numbers as floats, including authored counts and frame indexes.


static func number(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		var numeric: float = value
		return numeric if is_finite(numeric) else fallback
	return fallback


static func whole(value: Variant, fallback: int = -1) -> int:
	var numeric: float = number(value, NAN)
	if not is_finite(numeric) or numeric != floorf(numeric):
		return fallback
	return int(numeric)
