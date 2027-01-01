// The world's line for a shader that grows an outline itself, from the part's own mesh (simulated
// cloth, which cannot have a baked shell), for any character. Baked shells are grown and cut by the
// build instead and only need LINE_COLOUR.
//
// The generated include supplies the colour and full width. How it varies is carried by the mesh: each vertex's colour holds its line marks,
// baked into the mesh so the pattern stays fixed to the surface. Red is
// the vertex's share of the full width, green its gap mark: where the green is under LINE_GAP_CUT,
// the line is not drawn. A mesh without colours is white, which is an unbroken line of full width.

#include "outline_position.gdshaderinc"

varying float line_gap_mark;

// How far a line drawn by a shader grows a vertex out along its normal.
float line_grow(vec4 marks) {
	return LINE_WIDTH * marks.r;
}

// True where a line has broken off and nothing is to be drawn.
bool line_in_gap() {
	return line_gap_mark < LINE_GAP_CUT;
}
