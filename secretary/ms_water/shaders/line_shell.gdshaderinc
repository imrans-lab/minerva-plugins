#ifndef SHELL_COLOUR
#define SHELL_COLOUR LINE_COLOUR
#endif

void vertex() {
	POSITION = outline_position(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX);
}

void fragment() {
	ALBEDO = SHELL_COLOUR;
}
