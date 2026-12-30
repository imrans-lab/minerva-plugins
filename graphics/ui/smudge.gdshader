shader_type canvas_item;
render_mode blend_disabled;
// A finger goes from `a` to `b` (in pixels). It carries colour along, gives it to
// what it passes, and takes up new colour within about `memory` pixels. This is worked
// out for the whole way at once, so a fast pen leaves no gaps.
uniform sampler2D before : filter_linear, repeat_disable;
uniform sampler2D area : filter_nearest, repeat_disable;
uniform bool has_area = false;
uniform vec2 a;
uniform vec2 b;
uniform float radius = 1.0;
uniform float memory = 10.0;
const int STEPS = 20;
void fragment() {
	vec2 pixel = TEXTURE_PIXEL_SIZE;
	vec2 size = vec2(textureSize(before, 0));
	vec2 here = UV * size;
	vec4 old = texture(before, UV);
	float whole = distance(a, b);
	vec2 way = (b - a) / max(whole, 0.0001);
	float gone = clamp(dot(here - a, way), 0.0, whole);
	float away = distance(here, a + way * gone) / radius;
	float touched = 1.0 - smoothstep(0.6, 1.0, away);
	if (has_area && texture(area, UV).a < 0.5) {
		touched = 0.0;
	}
	vec4 carried = old;
	if (touched > 0.0 && gone > 0.0) {
		carried = vec4(0.0);
		float left = 1.0;
		for (int i = 0; i < STEPS; i++) {
			float next = exp(-gone * float(i + 1) / float(STEPS) / memory);
			carried += (left - next) * texture(before, (here - way * gone * (float(i) + 0.5) / float(STEPS)) / size);
			left = next;
		}
		carried += left * texture(before, (here - way * gone) / size);
	}
	COLOR = mix(old, carried, touched);
}
