shader_type canvas_item;
// Moving dashes along the edge of the chosen area, equally thin at every zoom.
void fragment() {
	vec2 pixel = vec2(dFdx(UV.x), dFdy(UV.y));
	float here = texture(TEXTURE, UV).a;
	float least = here;
	for (int i = 0; i < 4; i++) {
		vec2 there = UV + pixel * (i == 0 ? vec2(1.5, 0.0) : i == 1 ? vec2(-1.5, 0.0) : i == 2 ? vec2(0.0, 1.5) : vec2(0.0, -1.5));
		bool outside = any(lessThan(there, vec2(0.0))) || any(greaterThan(there, vec2(1.0)));
		least = min(least, outside ? 0.0 : texture(TEXTURE, there).a);
	}
	float dash = step(0.5, fract((FRAGCOORD.x + FRAGCOORD.y) / 12.0 - TIME * 1.5));
	COLOR = here > 0.5 && least < 0.5 ? vec4(vec3(dash), 1.0) : vec4(0.56, 0.54, 0.96, here > 0.5 ? 0.14 : 0.0);
}
