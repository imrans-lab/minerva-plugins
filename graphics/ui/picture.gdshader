shader_type canvas_item;
render_mode blend_premul_alpha;
// Pictures of the board come with their colours already multiplied by their alpha.
// COLOR in fragment() already has the texture in it, so the fading comes from vertex().
varying float strength;
void vertex() {
	strength = COLOR.a;
}
void fragment() {
	COLOR = texture(TEXTURE, UV) * strength;
}
