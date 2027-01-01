// Two-tone shading shared by Ms Water's materials.

// Chalkatoon’s pinned light direction, scoped to these materials.
uniform vec3 toon_light_direction = vec3(0.15, 0.35, 0.92);
// Shadow colour over lit colour, per channel, as measured on screen.
uniform vec3 shade_ratio = vec3(0.81, 0.855, 0.73);

vec3 toon(vec3 base, vec3 world_normal) {
	float lit = smoothstep(-0.12, 0.08, dot(normalize(world_normal), normalize(toon_light_direction)));
	// The ratio is a screen-space measure; shading maths runs in linear light.
	return mix(base * pow(shade_ratio, vec3(2.2)), base, lit);
}
