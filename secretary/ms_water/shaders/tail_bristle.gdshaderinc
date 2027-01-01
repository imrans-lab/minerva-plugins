// How the fur on Ms Water's tail stands up when she bristles. Shared by the tail and its outline.
//
// In the tail mesh texture coordinates, u is how
// far along the tail a point is, and v how far along a lock of fur (0 on the tail itself). The export
// turns v upside down, so here it is read as 1 - v. A lock's normal is the tail's own where the lock
// roots, so pushing a point out along its normal by more the further along the lock it is stands the
// lock up from the tail.

// 0 is fur lying flat, 1 is standing on end.
uniform float bristle = 0.0;
// How far a lock's tip lifts, and how much the whole tail swells, at a bristle of 1 (head radii).
const float BRISTLE_TIP_LIFT = 0.32;
const float BRISTLE_SWELL = 0.05;

float bristle_lift(vec2 uv) {
	return bristle * (BRISTLE_SWELL + BRISTLE_TIP_LIFT * (1.0 - uv.y));
}
