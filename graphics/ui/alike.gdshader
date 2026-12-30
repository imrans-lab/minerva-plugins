shader_type canvas_item;
render_mode blend_disabled;
// White where the picture has nearly this colour, else empty; with a gain, a stronger picture; with a
// gain below 0, the picture with its colours no longer multiplied by their alpha.
uniform sampler2D picture : filter_nearest;
uniform vec4 wanted;
uniform float tolerance = 0.12;
uniform float gain = 0.0;
// Compares the colours without their alpha, and what is empty counts as alike.
uniform bool or_empty = false;
void fragment() {
	vec4 here = texture(picture, UV);
	if (or_empty) {
		here = here.a < 0.1 ? wanted : vec4(here.rgb / here.a, 1.0);
	}
	COLOR = gain < 0.0 ? vec4(here.rgb / max(here.a, 0.001), here.a) : gain > 0.0 ? min(here * gain, vec4(1.0)) : vec4(distance(here, wanted) < tolerance ? 1.0 : 0.0);
}
