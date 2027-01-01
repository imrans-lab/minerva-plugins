#include "../assets/line_style.gdshaderinc"

// In view-space units. Where a pose folds or presses a surface into its own line,
// this lets the line stay behind it.
uniform float set_back = 0.05;

vec4 outline_position(mat4 projection, mat4 modelview, vec3 vertex) {
	vec4 seen = modelview * vec4(vertex, 1.0);
	seen.xyz += normalize(seen.xyz) * set_back;
	return projection * seen;
}
