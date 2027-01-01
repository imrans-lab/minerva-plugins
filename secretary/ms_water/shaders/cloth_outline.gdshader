// The outline of a piece of simulated cloth: the cloth again, grown outward by the world's line as
// its baked shell would be, seen from inside. A simulated mesh cannot share the bone-driven shell.
// The threads that tether a cloth's open edge are left out. scripts/ms_water_cloth.gd sets whether
// the mesh marks faces not to draw.
shader_type spatial;
render_mode unshaded, cull_front;

#include "line.gdshaderinc"

uniform bool tethered = false;

void vertex() {
	VERTEX += NORMAL * line_grow(COLOR);
	POSITION = outline_position(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX);
	line_gap_mark = COLOR.g;
}

void fragment() {
	if ((tethered && UV2.x > 0.0) || line_in_gap()) {
		discard;
	}
	ALBEDO = LINE_COLOUR;
}
