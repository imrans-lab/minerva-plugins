// The face drawn over a surface. Declare the face art and its pose, as face_projection.gdshaderinc does, first.

// At rest the irises already sit toward the nose, so they travel less far
// inward than outward: (toward the nose, away from it).
const vec2 IRIS_TRAVEL = vec2(0.5, 1.3);

// One frame of a strip, sampled at a face-pixel position; transparent outside its cell.
vec4 cell(sampler2D strip, vec2 face_px, vec4 rect, int frame, int frames) {
	vec2 uv = (face_px - rect.xy) / rect.zw;
	vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
	uv = clamp(uv, vec2(0.0), vec2(1.0));
	uv.x = (uv.x + float(frame)) / float(frames);
	vec4 texel = texture(strip, uv);
	texel.a *= inside.x * inside.y;
	return texel;
}

// `face_px` is the place on the drawn face, and `front` how far the surface there faces forward: only
// surfaces that do take the drawing.
vec3 with_face(vec3 colour, vec2 face_px, float front) {
	float side = face_px.x < FACE_CENTRE_PX.x ? -1.0 : 1.0;
	vec2 mirrored = vec2(FACE_CENTRE_PX.x - abs(face_px.x - FACE_CENTRE_PX.x), face_px.y);

	// Undo the brow's lift and turn to find which part of the drawn brow lands here.
	// In mirrored space +x is toward the nose, so the same turn suits both brows.
	vec2 from_pivot = mirrored - BROW_PIVOT + vec2(0.0, brow_px + side * brow_skew_px);
	vec2 brow_at = BROW_PIVOT + vec2(
		from_pivot.x * cos(brow_tilt) - from_pivot.y * sin(brow_tilt),
		from_pivot.x * sin(brow_tilt) + from_pivot.y * cos(brow_tilt));
	vec4 brow = cell(brow_tex, brow_at, BROW_CELL, 0, 1);
	colour = mix(colour, brow.rgb, brow.a * front);

	int blink_frame = side < 0.0 ? blink_frames.x : blink_frames.y;
	vec4 eyeball = cell(eye_under_tex, mirrored, EYE_CELL, blink_frame, BLINK_FRAMES);
	colour = mix(colour, eyeball.rgb, eyeball.a * front);
	// The iris slides under the lids and shows only where the eyeball does.
	float toward_nose = -side * gaze_px.x;
	toward_nose *= toward_nose > 0.0 ? IRIS_TRAVEL.x : IRIS_TRAVEL.y;
	vec2 iris_at = IRIS_CENTRE + (mirrored + vec2(-toward_nose, gaze_px.y) - IRIS_CENTRE) / iris_scale;
	vec4 iris = cell(iris_tex, iris_at, IRIS_CELL, 0, 1);
	colour = mix(colour, iris.rgb, iris.a * eyeball.a * front);
	// The pupil is an ellipse on the iris, and the highlight a rimmed white spot over both. They are
	// drawn here and not in the iris art so the pupil can change shape; each edge is softened over a pixel.
	float in_pupil = length((iris_at - PUPIL_CENTRE) / pupil_radii);
	float on_eye = iris.a * eyeball.a * front;
	colour = mix(colour, PUPIL_COLOUR, (1.0 - smoothstep(1.0 - fwidth(in_pupil), 1.0 + fwidth(in_pupil), in_pupil)) * on_eye);
	float from_highlight = length(iris_at - HIGHLIGHT_CENTRE);
	float soft = fwidth(from_highlight);
	colour = mix(colour, HIGHLIGHT_RIM_COLOUR, (1.0 - smoothstep(HIGHLIGHT_RIM_RADIUS - soft, HIGHLIGHT_RIM_RADIUS + soft, from_highlight)) * on_eye);
	colour = mix(colour, vec3(1.0), (1.0 - smoothstep(HIGHLIGHT_RADIUS - soft, HIGHLIGHT_RADIUS + soft, from_highlight)) * on_eye);
	vec4 lids = cell(eye_over_tex, mirrored, EYE_CELL, blink_frame, BLINK_FRAMES);
	colour = mix(colour, lids.rgb, lids.a * front);

	vec4 mouth = cell(mouth_tex, face_px, MOUTH_CELL, mouth_frame, MOUTH_FRAMES);
	colour = mix(colour, mouth.rgb, mouth.a * front);
	return colour;
}
