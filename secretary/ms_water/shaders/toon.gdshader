// Two-tone toon surface with a flat colour, a texture, or both.
shader_type spatial;
render_mode unshaded;

#include "toon.gdshaderinc"

uniform vec4 colour : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap;

void fragment() {
	vec3 base = colour.rgb * texture(albedo_tex, UV).rgb;
	ALBEDO = toon(base, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
