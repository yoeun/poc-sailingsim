// Sea floor (ticket 54, world/region/seabed_mesh.gd): flat shaded low-poly triangles, each
// coloured by the bottom type under its provoking vertex (sRGB vertex colours). The water
// above tints it: red fades first, then green, so sand reads turquoise a few metres down.
// Ticket 72 (re-judge): world-anchored patches (pale sand, darker grass and rubble) so a lagoon
// floor is not one flat wash, soft caustics in the shallows, and softer shadows (the water
// above scatters light into them).
shader_type spatial;
render_mode cull_disabled, diffuse_lambert;

uniform vec3 absorption = vec3(0.22, 0.06, 0.035); // per metre of water, linear colour
uniform float patch_m = 28.0; // size of the floor's light and dark patches
uniform float patch_amp = 0.22; // their brightness swing (x1 +- this)
uniform vec3 grass_tint : source_color = vec3(0.45, 0.55, 0.32); // darker patches lean this way
uniform float grass_share = 0.35; // how far the darkest patches lean to grass_tint
uniform float caustic_m = 2.5; // caustic cell size
uniform float caustic_strength = 0.3; // brightening on the caustic lines in 1-2 m of water
uniform float caustic_depth_m = 9.0; // caustics are gone this deep
uniform float shadow_strength = 0.45; // share of a shadow the floor shows

varying flat vec3 v_col;
varying float v_depth;
varying vec3 v_world;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

// Distance to the nearest cell edge of a moving Voronoi pattern: small on the bright lines.
float caustic_edge(vec2 p, float t) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			float h = hash21(i + g);
			vec2 o = 0.5 + 0.4 * sin(t * (0.6 + 0.5 * h) + TAU * vec2(h, fract(h * 7.31)));
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return d2 - d1;
}

void vertex() {
	vec3 c = COLOR.rgb;
	v_col = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_depth = max(-v_world.y, 0.0);
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	vec2 p = v_world.xz / patch_m;
	float pn = 0.6 * value_noise(p) + 0.4 * value_noise(p * 2.3 + vec2(31.7, 11.3));
	vec3 col = v_col * (1.0 + patch_amp * (pn * 2.0 - 1.0));
	col = mix(col, col * grass_tint * 1.6, grass_share * smoothstep(0.45, 0.2, pn));
	// Caustics: fade with depth and with the pixel footprint (no shimmer far off).
	float fp = length(fwidth(v_world.xz)) / caustic_m;
	float c_fade = (1.0 - smoothstep(1.5, caustic_depth_m, v_depth)) * (1.0 - smoothstep(0.08, 0.3, fp));
	if (c_fade > 0.0) {
		// Domain-warped and patchy, two scales summed, so the lines never read as a regular net.
		vec2 q = v_world.xz / caustic_m;
		q += 0.6 * vec2(value_noise(q * 0.35 + 3.1), value_noise(q * 0.35 + 9.7)) - 0.3;
		float e1 = caustic_edge(q, TIME * 0.8);
		float e2 = caustic_edge(q * 1.7 + vec2(5.3, 1.9), TIME * 1.1);
		float lines = (1.0 - smoothstep(0.0, 0.07, e1)) * 0.6 + (1.0 - smoothstep(0.0, 0.06, e2)) * 0.4;
		float patchy = smoothstep(0.25, 0.75, value_noise(v_world.xz / (caustic_m * 5.0) + 21.0));
		col *= 1.0 + caustic_strength * c_fade * lines * patchy;
	}
	ALBEDO = col * exp(-absorption * v_depth);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float att = mix(1.0, ATTENUATION, shadow_strength);
	DIFFUSE_LIGHT += LIGHT_COLOR * att * ndl / PI;
}
