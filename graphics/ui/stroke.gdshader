shader_type canvas_item;
// Keeps a stroke visible when zoomed far out, where it would be thinner than a pixel.
// UV holds the way from the stroke's middle line to this corner, in board units.
const float THINNEST = 0.6; // half a line, in screen pixels

void vertex() {
	float half_width = length(UV);
	float pixels_per_unit = length((CANVAS_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xy);
	float missing = THINNEST / pixels_per_unit - half_width;
	if (half_width > 0.0 && missing > 0.0) {
		VERTEX += UV / half_width * missing;
	}
}
