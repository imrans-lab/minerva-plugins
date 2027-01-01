shader_type spatial;
render_mode unshaded;
// Her whiskers, posed here so that they can lie along her cheek.
//
// Each side's whiskers sweep, fan and droop about the whisker pad as one stiff part. Wherever that
// would put a whisker closer to her head than it grows, it is pushed straight out of her head again,
// so whiskers swept back bend round her cheek, lying on her fur, and do not pass through it.

#include "whisker_pose.gdshaderinc"
// A whisker is a drawn line, so it is the world's line colour.
#include "../assets/line_style.gdshaderinc"

// 1 for the whiskers on her left (model +X), -1 for the ones on her right, which are their mirror image.
uniform float side = 1.0;
// Where her left whisker pad is in the head model's space.
uniform vec3 pad;
// How far the whiskers are turned forward about the upright and tipped down at the tips, in radians,
// and how tall their fan is against its drawn height.
uniform float sweep = 0.0;
uniform float droop = 0.0;
uniform float fan = 1.0;

void vertex() {
	// Worked out for her left whiskers; her right ones are mirrored into place and back.
	vec3 posed = whisker_posed(VERTEX * vec3(side, 1.0, 1.0), pad, sweep, droop, fan);
	VERTEX = (posed - pad) * vec3(side, 1.0, 1.0);
}

void fragment() {
	ALBEDO = LINE_COLOUR;
}
