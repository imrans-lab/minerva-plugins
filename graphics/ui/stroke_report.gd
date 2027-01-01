extends RefCounted
## Turns one finished stroke into the numbers that explain how it felt.

const PenSample = preload("pen_sample.gd")
const StrokeReport = preload("stroke_report.gd")


static func measure(samples: Array[PenSample], frame_waits_ms: PackedFloat32Array) -> Dictionary:
	var longest_gap := 0.0
	var pressures := PackedFloat32Array()
	for i: int in range(1, samples.size()):
		longest_gap = maxf(longest_gap, samples[i].position.distance_to(samples[i - 1].position))
		pressures.append(samples[i].pressure)
	var seconds := 0.0
	if samples.size() > 1:
		seconds = (samples[-1].time_usec - samples[0].time_usec) / 1_000_000.0
	pressures.sort()
	frame_waits_ms.sort()
	return {
		"samples": samples.size(),
		"seconds": seconds,
		"samples_per_second": (samples.size() - 1) / seconds if seconds > 0.0 else 0.0,
		"longest_gap": longest_gap,
		"pressure_low": pressures[0] if not pressures.is_empty() else 0.0,
		"pressure_high": pressures[-1] if not pressures.is_empty() else 0.0,
		"wait_typical_ms": _at(frame_waits_ms, 0.5),
		"wait_worst_ms": _at(frame_waits_ms, 1.0),
	}


static func _at(sorted_values: PackedFloat32Array, share: float) -> float:
	if sorted_values.is_empty():
		return 0.0
	return sorted_values[int((sorted_values.size() - 1) * share)]
