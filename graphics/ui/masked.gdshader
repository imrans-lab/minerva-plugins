shader_type canvas_item;
render_mode unshaded, blend_disabled;
// The picture where the mask is white, and a little beyond, with a soft edge. Its colours
// come out multiplied by their alpha, as the board keeps them.
uniform sampler2D mask : filter_linear;
uniform float reach = 0.012;
void fragment() {
	float near = texture(mask, UV).a;
	for (int ring = 1; ring <= 3; ring++) {
		for (int i = 0; i < 16; i++) {
			float angle = float(i) * 0.392699;
			near += texture(mask, UV + vec2(cos(angle), sin(angle)) * reach * float(ring) / 3.0).a;
		}
	}
	float strength = smoothstep(0.0, 0.4, near / 49.0);
	COLOR = vec4(texture(TEXTURE, UV).rgb * strength, strength);
}
