// Ms Water's tail: toon fur with a tabby's rings and a darker tip, and fur that can bristle.
shader_type spatial;
render_mode unshaded;

#include "toon.gdshaderinc"
#include "tail_bristle.gdshaderinc"

uniform vec4 colour : source_color = vec4(1.0);
uniform vec4 ring_colour : source_color = vec4(0.6, 0.7, 0.3, 1.0);

// Where the rings are along the tail (0 at its root, 1 at its tip), half the width of a ring, and
// where the darker tip begins.
const float RINGS[4] = float[](0.34, 0.50, 0.65, 0.79);
const float RING_HALF_WIDTH = 0.032;
const float TIP_FROM = 0.905;

void vertex() {
	VERTEX += NORMAL * bristle_lift(UV);
}

void fragment() {
	float along = UV.x;
	float soft = max(fwidth(along), 0.002);
	float ringed = smoothstep(TIP_FROM - soft, TIP_FROM + soft, along);
	for (int i = 0; i < RINGS.length(); i++) {
		ringed = max(ringed, 1.0 - smoothstep(RING_HALF_WIDTH - soft, RING_HALF_WIDTH + soft, abs(along - RINGS[i])));
	}
	ALBEDO = toon(mix(colour.rgb, ring_colour.rgb, ringed), (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
