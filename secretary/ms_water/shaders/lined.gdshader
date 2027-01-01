// Cloth seen from both sides: the two-tone toon surface on its outside, and one flat lining colour on
// its inside. For a part that is one open layer, such as a sleeve, whose inside shows at its opening.
// The threads that tether simulated cloth's open edge (see scripts/ms_water_cloth.gd) are not drawn.
shader_type spatial;
render_mode unshaded, cull_disabled;

#include "toon.gdshaderinc"

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap;
uniform vec4 lining : source_color = vec4(1.0);
// Set for a tethered simulated cloth, whose mesh marks the faces not to draw with its second
// texture coordinates. Other meshes have no second set, and what is read there means nothing.
uniform bool tethered = false;

void fragment() {
	if (tethered && UV2.x > 0.0) {
		discard;
	}
	if (FRONT_FACING) {
		ALBEDO = toon(texture(albedo_tex, UV).rgb, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	} else {
		ALBEDO = lining.rgb;
	}
}
