// The outline shell of Ms Water's tail, in the world's line. It bristles with the tail it surrounds.
shader_type spatial;
render_mode unshaded;

// Its gaps are already cut out of the baked shell.
#include "outline_position.gdshaderinc"
#include "tail_bristle.gdshaderinc"

varying float along_lock;

void vertex() {
	// The shell is the tail's surface turned inside out, and its normals with it, so it swells the
	// other way along them. That is right for the tail itself. A lock's shell has no normal that says
	// which way the lock stands up, so it cannot follow a lock that does.
	along_lock = 1.0 - UV.y;
	VERTEX -= NORMAL * bristle * BRISTLE_SWELL;
	POSITION = outline_position(PROJECTION_MATRIX, MODELVIEW_MATRIX, VERTEX);
}

void fragment() {
	// So a lock that is standing up goes without its outline.
	if (bristle > 0.02 && along_lock > 0.01) {
		discard;
	}
	ALBEDO = LINE_COLOUR;
}
