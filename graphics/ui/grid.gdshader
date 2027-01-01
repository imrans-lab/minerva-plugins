shader_type canvas_item;
// Dots fixed to the board. FRAGCOORD is in screen pixels.
uniform float spacing = 32.0;
uniform vec2 start = vec2(0.0);

void fragment() {
	vec2 cell = mod(FRAGCOORD.xy - start + spacing * 0.5, spacing) - spacing * 0.5;
	COLOR.a *= 1.0 - smoothstep(0.8, 1.6, length(cell));
}
