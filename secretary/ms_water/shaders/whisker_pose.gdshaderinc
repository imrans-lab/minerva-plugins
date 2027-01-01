#include "../assets/head_shape.gdshaderinc"

// Clear of the smooth shape of her head by this much, a whisker is clear of the fur standing on it.
const float OFF_HER_FUR = 0.18;

vec3 turned(vec3 p, vec3 axis, float angle) {
	return p * cos(angle) + cross(axis, p) * sin(angle) + axis * dot(axis, p) * (1.0 - cos(angle));
}

// Where a point `grown` from her left whisker pad goes, in the head model's space.
vec3 whisker_posed(vec3 grown, vec3 pad, float sweep, float droop, float fan) {
	vec3 posed = turned(turned(grown * vec3(1.0, fan, 1.0), vec3(0.0, 0.0, 1.0), -droop), vec3(0.0, 1.0, 0.0), -sweep) + pad;
	// A whisker keeps the room it grows with, up to what the fur needs; its root sits in her skin.
	float room = min(head_distance(grown + pad), OFF_HER_FUR);
	for (int i = 0; i < 2; i++) {
		posed += head_outward(posed) * max(room - head_distance(posed), 0.0);
	}
	return posed;
}
