// Shared head shader. Include a character's generated face layout and toon shading first.
//
// The face parts are flat art projected straight on from the front of the head
// (model +Z), in the same pixel space the art was drawn in. Each part lives in a
// cell of that space; strips hold one frame per cell width. Eyes, irises and
// brows are drawn once for the -X side and mirrored.

uniform sampler2D fur_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D brow_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D eye_under_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D eye_over_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D iris_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D mouth_tex : source_color, filter_linear_mipmap, repeat_disable;

uniform int mouth_frame = 0;
// Lid frame for the eye on screen left (x) and on screen right (y), so one can close alone.
uniform ivec2 blink_frames = ivec2(0);
// Iris shift in face pixels: +x toward model +X, +y up.
uniform vec2 gaze_px = vec2(0.0);
// Brow lift in face pixels.
uniform float brow_px = 0.0;
// Extra lift for the +X brow and the same drop for the -X brow, in face pixels.
uniform float brow_skew_px = 0.0;
// Brow turn in radians: positive raises the inner ends (sad), negative lowers them (angry).
uniform float brow_tilt = 0.0;
// Iris size relative to its drawn size: small reads as shock, large as delight.
uniform float iris_scale = 1.0;
// Half-width and half-height of the pupil in face pixels: a cat's pupil, from a narrow upright slit to wide open.
uniform vec2 pupil_radii = vec2(35.0, 45.0);

#include "face_parts.gdshaderinc"

varying vec3 model_position;
varying vec3 model_normal;

void vertex() {
	model_position = VERTEX;
	model_normal = NORMAL;
}

void fragment() {
	vec2 face_px = FACE_CENTRE_PX + vec2(model_position.x, -model_position.y) * FACE_PX_PER_UNIT;
	float front = smoothstep(0.03, 0.12, normalize(model_normal).z);
	vec3 colour = with_face(texture(fur_tex, UV).rgb, face_px, front);
	ALBEDO = toon(colour, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
