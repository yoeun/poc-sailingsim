// Sea floor (#79, world/region/seabed_mesh.gd). The water above tints it: red fades first,
// then green, so sand reads turquoise a few metres down.
// #97 (re-judge): world-anchored light and dark patches, soft caustics in the shallows, and
// softer shadows (the water above scatters light into them).
// #106: the floor reads Seabed's own maps (SeabedMesh hands each region or patch its depth
// and bottom images), so the mesh's 10 m triangles never show: normals come from the depth map
// at each vertex (smooth), and the bottom type is blended per pixel between map pixels along
// noise-warped edges (soft, irregular patches). Visual-only detail on top: seagrass meadows on
// sand, coral heads with rubble between them, mottled rock, kelp and mud. Gameplay types stay
// the bottom map's (grounding, anchoring). Without maps (has_map false) the vertex colours and
// flat face normals of #79 are drawn.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert;

uniform vec3 absorption = vec3(0.22, 0.06, 0.035); // per metre of water, linear colour
uniform float patch_m = 28.0; // size of the floor's light and dark patches
uniform float patch_amp = 0.22; // their brightness swing (x1 +- this)
uniform float caustic_m = 2.5; // caustic cell size
uniform float caustic_strength = 0.3; // brightening on the caustic lines in 1-2 m of water
uniform float caustic_depth_m = 9.0; // caustics are gone this deep
uniform float shadow_strength = 0.45; // share of a shadow the floor shows

// The map this mesh was built from (SeabedMesh sets these per region and per seabed patch).
uniform bool has_map = false;
uniform sampler2D map_depth : filter_nearest, repeat_disable; // metres below LAT (FORMAT_RF)
uniform sampler2D map_bottom : filter_nearest, repeat_disable; // Seabed.CODE_* (FORMAT_L8)
uniform vec2 map_origin = vec2(0.0); // world x, z of the map's north-west corner
uniform float map_px = 5.0; // metres per map pixel
uniform float datum_m = 0.0; // LAT below MSL (Seabed.datum_m)
uniform float land_y = -0.2; // SeabedMesh.LAND_Y
uniform float normal_step_m = 10.0; // central difference step of the smooth normals

// Issue #117: where the sea over this pixel is opaque (ocean.gdshader: 30 m deep or more), the
// pixel is never seen and gets no bottom colours. "Over" is where the line of sight enters the
// water, not above the floor point: a low view looks through the shallows far out under the deep.
uniform float opaque_depth_m = 1000.0; // SeabedMesh: 30 m and a margin for the waves
uniform float tide_m = 0.0; // above MSL; SeabedMesh keeps it up to date

// Look knobs (RegionData.seabed_look overrides any of them by name).
uniform float edge_warp_px = 0.8; // bottom edges wander this far (map pixels)
uniform float edge_noise_px = 3.0; // size of their wiggles (map pixels)
uniform float edge_soft = 0.7; // share of a map pixel each edge blends over
uniform vec3 sand_color : source_color = vec3(0.890, 0.827, 0.627); // #e3d3a0
uniform vec3 mud_color : source_color = vec3(0.541, 0.478, 0.353); // #8a7a5a
uniform vec3 rock_color : source_color = vec3(0.435, 0.416, 0.392); // #6f6a64
uniform vec3 weed_color : source_color = vec3(0.290, 0.290, 0.165); // kelp, olive brown
uniform vec3 rock_algae_color : source_color = vec3(0.420, 0.400, 0.250); // film on rock
uniform float rock_algae = 0.35; // how far rock leans to rock_algae_color in patches
uniform vec3 seagrass_color : source_color = vec3(0.460, 0.540, 0.300);
uniform float seagrass_threshold = 0.62; // seagrass covers sand where its noise is above this
uniform float seagrass_m = 16.0; // meadow size
uniform float seagrass_min_depth_m = 1.2; // none on the drying reef flat
uniform float seagrass_max_depth_m = 8.0; // none deeper (too little light)
uniform vec3 coral_a : source_color = vec3(0.880, 0.560, 0.500); // salmon pink
uniform vec3 coral_b : source_color = vec3(0.880, 0.720, 0.460); // ochre boulder coral
uniform vec3 coral_c : source_color = vec3(0.760, 0.540, 0.680); // mauve
uniform vec3 coral_d : source_color = vec3(0.660, 0.680, 0.460); // pale olive
uniform vec3 rubble_color : source_color = vec3(0.780, 0.730, 0.600); // between the heads
uniform float coral_cell_m = 6.0; // one coral head per cell this size
uniform float coral_head_mix = 1.0; // 1: heads with rubble between; 0: solid coral (fine maps)
uniform float map_edge_blend_m = 25.0; // a fine map's coral turns to heads this near its edge

varying flat vec3 v_col;
varying float v_depth;
varying vec3 v_world;
varying vec3 v_nrm; // world normal from the depth map (has_map)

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

// Charted depth (below LAT) at world point w, bilinear between pixel centres (as Seabed).
float depth_lat(vec2 w) {
	ivec2 size = textureSize(map_depth, 0);
	vec2 t = clamp((w - map_origin) / map_px - 0.5, vec2(0.0), vec2(size - 1));
	ivec2 i = ivec2(floor(t));
	ivec2 j = min(i + 1, size - 1);
	vec2 f = t - vec2(i);
	float a = mix(texelFetch(map_depth, i, 0).r, texelFetch(map_depth, ivec2(j.x, i.y), 0).r, f.x);
	float b = mix(texelFetch(map_depth, ivec2(i.x, j.y), 0).r, texelFetch(map_depth, j, 0).r, f.x);
	return mix(a, b, f.y);
}

// SeabedMesh.vertex_y: the floor's height at w.
float floor_y(vec2 w) {
	return min(-(depth_lat(w) + datum_m), land_y);
}

// Weights (mud, coral, rock, weed) of the map pixel t; sand and land are the rest.
vec4 code_weights(ivec2 t) {
	t = clamp(t, ivec2(0), textureSize(map_bottom, 0) - 1);
	float c = floor(texelFetch(map_bottom, t, 0).r * 255.0 + 0.5);
	return vec4(float(c == 2.0), float(c == 3.0), float(c == 4.0), float(c == 5.0));
}

// The four coral colours along h in 0..1; blend 0 gives hard steps, larger values soft ones.
vec3 coral_palette(float h, float blend) {
	vec3 c = mix(coral_a, coral_b, smoothstep(0.25 - blend, 0.25 + blend, h));
	c = mix(c, coral_c, smoothstep(0.5 - blend, 0.5 + blend, h));
	return mix(c, coral_d, smoothstep(0.75 - blend, 0.75 + blend, h));
}

// Coral at w: heads (one per coral_cell_m cell, varied colour and size) with pale rubble between;
// detail 0 (far off) gives their average.
vec3 coral_at(vec2 w, float detail, float head_mix) {
	vec3 rubble = rubble_color * (0.85 + 0.3 * value_noise(w * 0.9));
	vec2 p = w / coral_cell_m;
	vec2 ip = floor(p);
	vec2 fp = fract(p);
	float head = 0.0;
	float rel = 1.0;
	float hid = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 id = ip + g;
			vec2 o = 0.2 + 0.6 * vec2(hash21(id), hash21(id + 19.7));
			float r = 0.18 + 0.32 * hash21(id + 3.3);
			// Lumpy outline: the radius wobbles with the angle.
			vec2 d = g + o - fp;
			float a = atan(d.y, d.x);
			float ph = hash21(id + 7.1) * TAU;
			r *= 0.86 + 0.09 * sin(a * 2.0 + ph) + 0.06 * sin(a * 5.0 + ph * 3.0);
			float q = length(d) / r;
			if (q < rel) {
				rel = q;
				hid = hash21(id + 11.9);
			}
		}
	}
	head = 1.0 - smoothstep(0.8, 1.0, rel);
	// Fine maps (dive sites) draw their own heads: solid coral, colour drifting smoothly.
	float solid_h = 0.7 * value_noise(w / 7.0 + 2.7) + 0.3 * value_noise(w / 2.5 + 8.1);
	head = mix(1.0, head, head_mix);
	float lumps = value_noise(w * 1.3 + 4.4); // knobbly surface: light tops, shaded gaps
	rel = mix(0.15 + 0.5 * (1.0 - lumps), rel, head_mix);
	// Solid coral: ochre and salmon drifting, a few mauve and olive colonies, toned toward rubble.
	vec3 solid = mix(coral_b, coral_a, smoothstep(0.35, 0.65, solid_h));
	float accent = value_noise(w / 4.0 + 13.3);
	solid = mix(solid, mix(coral_c, coral_d, smoothstep(0.4, 0.6, value_noise(w / 9.0 + 2.0))), smoothstep(0.68, 0.8, accent));
	solid = mix(solid, rubble_color, 0.3);
	vec3 c = mix(solid, coral_palette(hid, 0.0), head_mix);
	float mottle = 0.7 * value_noise(w * 2.2) + 0.3 * value_noise(w * 6.0 + 2.0);
	c *= 0.8 + 0.35 * mix(0.5, mottle, detail);
	c *= 1.0 - 0.22 * smoothstep(0.3, 1.0, rel); // the head's flank in its own shade
	vec3 near = mix(rubble, c, head);
	vec3 avg = mix(rubble_color, 0.25 * (coral_a + coral_b + coral_c + coral_d), mix(1.0, 0.45, head_mix));
	return mix(avg, near, detail);
}

vec3 rock_at(vec2 w, float detail) {
	float n = 0.6 * value_noise(w * 0.5) + 0.4 * value_noise(w * 1.7 + 3.0);
	vec3 c = rock_color * (0.7 + 0.6 * mix(0.5, n, detail));
	float algae = smoothstep(0.45, 0.7, value_noise(w * 0.12 + 9.0));
	return mix(c, rock_algae_color * (0.8 + 0.4 * n), rock_algae * algae);
}

vec3 weed_at(vec2 w, float detail) {
	float strands = value_noise(w * vec2(1.6, 0.5)) * 0.6 + value_noise(w * 0.3 + 4.0) * 0.4;
	return weed_color * (0.7 + 0.6 * mix(0.5, strands, detail));
}

vec3 sand_at(vec2 w, float detail, float depth) {
	vec3 c = sand_color;
	float gn = 0.65 * value_noise(w / seagrass_m + 7.1) + 0.35 * value_noise(w / (seagrass_m * 0.3) + 3.7);
	float g = smoothstep(seagrass_threshold - 0.04, seagrass_threshold + 0.04, gn);
	g *= smoothstep(seagrass_min_depth_m, seagrass_min_depth_m + 1.0, depth);
	g *= 1.0 - smoothstep(seagrass_max_depth_m * 0.5, seagrass_max_depth_m, depth);
	if (g > 0.0) {
		float blades = 0.6 * value_noise(w * 1.8) + 0.4 * value_noise(w * 4.5 + 1.3);
		vec3 grass = seagrass_color * (0.8 + 0.4 * mix(0.5, blades, detail));
		c = mix(c, grass, g);
	}
	return c;
}

void vertex() {
	vec3 c = COLOR.rgb;
	v_col = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_depth = max(-v_world.y, 0.0);
	v_nrm = vec3(0.0, 1.0, 0.0);
	if (has_map) {
		vec2 w = v_world.xz;
		float s = normal_step_m;
		float hx = floor_y(w + vec2(s, 0.0)) - floor_y(w - vec2(s, 0.0));
		float hz = floor_y(w + vec2(0.0, s)) - floor_y(w - vec2(0.0, s));
		v_nrm = normalize(vec3(-hx, 2.0 * s, -hz));
	}
}

// The sea is opaque where the line of sight to this pixel enters it.
bool under_opaque_water(vec3 cam) {
	float drop = cam.y - v_world.y;
	if (!has_map || cam.y <= tide_m || drop <= 0.0) {
		return false;
	}
	vec2 entry = mix(cam.xz, v_world.xz, (cam.y - tide_m) / drop);
	ivec2 size = textureSize(map_depth, 0);
	ivec2 t = ivec2(floor((entry - map_origin) / map_px));
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return false;
	}
	return texelFetch(map_depth, t, 0).r + datum_m + tide_m > opaque_depth_m;
}

void fragment() {
	vec2 w = v_world.xz;
	float footprint = length(fwidth(w)); // derivatives before any branch
	vec3 flat_n = cross(dFdx(VERTEX), dFdy(VERTEX));
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
	if (under_opaque_water(CAMERA_POSITION_WORLD)) {
		ALBEDO = sand_color * exp(-absorption * v_depth); // plain, should a wave uncover it
		NORMAL = normalize((VIEW_MATRIX * vec4(v_nrm, 0.0)).xyz);
	} else {
		vec3 col = v_col;
		if (has_map) {
			// Always the upper side's normal (the floor is seen from above; skirts don't matter).
			NORMAL = normalize((VIEW_MATRIX * vec4(v_nrm, 0.0)).xyz);
			// Blend the four nearest map pixels' bottoms along warped, softened edges.
			vec2 tw = (w - map_origin) / map_px;
			vec2 q = tw / edge_noise_px;
			vec2 warp = vec2(value_noise(q), value_noise(q + vec2(17.3, 5.1))) * 2.0 - 1.0;
			warp += 0.5 * (vec2(value_noise(q * 2.7 + 3.0), value_noise(q * 2.7 + 8.0)) * 2.0 - 1.0);
			vec2 t = tw + edge_warp_px * warp - 0.5;
			ivec2 i = ivec2(floor(t));
			vec2 f = smoothstep(vec2(0.5 - 0.5 * edge_soft), vec2(0.5 + 0.5 * edge_soft), fract(t));
			vec4 wt = mix(
				mix(code_weights(i), code_weights(i + ivec2(1, 0)), f.x),
				mix(code_weights(i + ivec2(0, 1)), code_weights(i + ivec2(1, 1)), f.x),
				f.y
			);
			float sand_w = max(1.0 - (wt.x + wt.y + wt.z + wt.w), 0.0);
			// Fine detail fades out where a pixel covers more than a few decimetres (no shimmer).
			float detail = 1.0 - smoothstep(0.15, 0.5, footprint);
			col = vec3(0.0);
			if (sand_w > 0.001) {
				col += sand_w * sand_at(w, detail, v_depth);
			}
			if (wt.x > 0.001) {
				col += wt.x * mud_color * (0.85 + 0.3 * mix(0.5, value_noise(w * 0.6), detail));
			}
			if (wt.y > 0.001) {
				// Near a fine map's edge its coral turns into the region's heads (no seam).
				vec2 m_size = vec2(textureSize(map_bottom, 0)) * map_px;
				vec2 rel_pos = w - map_origin;
				float d_edge = min(min(rel_pos.x, rel_pos.y), min(m_size.x - rel_pos.x, m_size.y - rel_pos.y));
				float head_mix = mix(1.0, coral_head_mix, smoothstep(0.0, map_edge_blend_m, d_edge));
				col += wt.y * coral_at(w, detail, head_mix);
			}
			if (wt.z > 0.001) {
				col += wt.z * rock_at(w, detail);
			}
			if (wt.w > 0.001) {
				col += wt.w * weed_at(w, detail);
			}
		} else {
			vec3 n = normalize(flat_n);
			if (dot(n, VIEW) < 0.0) {
				n = -n;
			}
			NORMAL = n;
		}
		vec2 p = w / patch_m;
		float pn = 0.6 * value_noise(p) + 0.4 * value_noise(p * 2.3 + vec2(31.7, 11.3));
		col *= 1.0 + patch_amp * (pn * 2.0 - 1.0);
		// Caustics: fade with depth and with the pixel footprint (no shimmer far off).
		float fp = footprint / caustic_m;
		float c_fade = (1.0 - smoothstep(1.5, caustic_depth_m, v_depth)) * (1.0 - smoothstep(0.08, 0.3, fp));
		if (c_fade > 0.0) {
			// Domain-warped and patchy, two scales summed, so the lines never read as a regular net.
			vec2 cq = w / caustic_m;
			cq += 0.6 * vec2(value_noise(cq * 0.35 + 3.1), value_noise(cq * 0.35 + 9.7)) - 0.3;
			float e1 = caustic_edge(cq, TIME * 0.8);
			float e2 = caustic_edge(cq * 1.7 + vec2(5.3, 1.9), TIME * 1.1);
			float lines = (1.0 - smoothstep(0.0, 0.07, e1)) * 0.6 + (1.0 - smoothstep(0.0, 0.06, e2)) * 0.4;
			float patchy = smoothstep(0.25, 0.75, value_noise(w / (caustic_m * 5.0) + 21.0));
			col *= 1.0 + caustic_strength * c_fade * lines * patchy;
		}
		ALBEDO = col * exp(-absorption * v_depth);
	}
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	// Only the sun's shadow is softened; other lights keep their distance falloff (#12).
	float att = LIGHT_IS_DIRECTIONAL ? mix(1.0, ATTENUATION, shadow_strength) : ATTENUATION;
	DIFFUSE_LIGHT += LIGHT_COLOR * att * ndl / PI;
}
