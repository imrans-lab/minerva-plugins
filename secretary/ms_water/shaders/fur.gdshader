// The fur of Ms Water's body: toon shading in one colour, with a tabby's stripes where the model asks for them.
//
// The mesh texture coordinate u counts stripes
// (a stripe is centred wherever u is a whole number and a half, from 1.5 up; plain fur has u below
// 1), and v says whether this side of the limb is striped at all. The export turns v upside down,
// so here 1 is striped.
shader_type spatial;
render_mode unshaded;

#include "toon.gdshaderinc"

uniform vec4 colour : source_color = vec4(1.0);
uniform vec4 stripe_colour : source_color = vec4(0.6, 0.7, 0.3, 1.0);

// Half the width of a stripe, as a share of the distance from one stripe to the next.
const float STRIPE_HALF_WIDTH = 0.22;

void fragment() {
	float soft = max(fwidth(UV.x), 0.002);
	float striped = 1.0 - smoothstep(STRIPE_HALF_WIDTH - soft, STRIPE_HALF_WIDTH + soft, abs(fract(UV.x) - 0.5));
	striped *= step(1.0, UV.x) * smoothstep(0.45, 0.55, UV.y);
	ALBEDO = toon(mix(colour.rgb, stripe_colour.rgb, striped), (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
