// Low-poly Gerstner ocean. The displacement must match Waves.displacement() in sim/waves.gd
// (tests/test_waves.gd ports it and checks parity), lagoon shelter and shallow-water damping
// included (#79). World.xz is the wave rest point.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx, depth_draw_always;

uniform vec2 wave_dirs[4];
uniform float wave_amp[4];
uniform float wave_len[4];
uniform float wave_k[4]; // TAU / wave_len and sqrt(G k), worked out once by the script (#117)
uniform float wave_omega[4];
uniform float wave_phase[4]; // Waves.wave_phase: continuous phases while the sea state changes
uniform float steepness = 0.55;
uniform float time = 0.0;
uniform bool far = false;

uniform float default_depth = 50.0;
uniform float outside_depth = 60.0; // beyond depth_rect (Seabed.OUTSIDE_DEPTH_M)
uniform bool depth_tex_enabled = false;
// Region depth image (#79), R16: r * 655.35 = depth below LAT + 10 m.
uniform sampler2D depth_tex : filter_linear, repeat_disable;
uniform vec4 depth_rect = vec4(0.0, 0.0, 1.0, 1.0); // x, z, width, height (m)
uniform float datum_m = 0.0; // LAT below MSL (sum of tide amplitudes)
uniform float tide_m = 0.0; // tide above MSL (#69)
uniform bool shelter_tex_enabled = false;
uniform sampler2D shelter_tex : filter_linear, repeat_disable; // lagoon shelter, 0..1
uniform vec4 shelter_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float visibility_m = 12.0; // shallow water is see-through (WaterConfig.visibility_m)
uniform float alpha_min = 0.35; // the clearest shallows (WaterConfig.alpha_min)

uniform vec3 deep_color : source_color = vec3(0.043, 0.310, 0.478); // #0b4f7a, >= 40 m
uniform vec3 mid_color : source_color = vec3(0.114, 0.561, 0.702); // #1d8fb3, 10 m
uniform vec3 shallow_color : source_color = vec3(0.310, 0.820, 0.773); // #4fd1c5, 3 m
uniform vec3 sand_color : source_color = vec3(0.902, 0.847, 0.659); // #e6d8a8, 0 m
uniform vec3 sky_color : source_color = vec3(0.749, 0.890, 0.961); // #bfe3f5

// Distance look (#97), from WaterConfig; the haze colour (background x haze_dim) and fog
// density follow the World's Environment (owned by Weather until the sky, #47), set by
// GerstnerOcean. Writing FOG replaces the engine's fog on the sea.
uniform float cell_m = 3.0; // near grid cell size
uniform float facet_full_px = 6.0; // flat facets at least this many pixels wide stay flat
uniform float facet_smooth_px = 2.0; // facets this small or smaller use the smooth normal
uniform float facet_min_px = 1.5; // ... and facets squashed this thin one way (#107)
uniform float calm_facet_gain = 2.5; // facet tilt x this in calm water (shading only)
uniform float calm_amp_lo_m = 0.05; // local summed wave amplitude where the full gain applies
uniform float calm_amp_hi_m = 0.35; // ... and where it is gone
uniform float aa_lo = 0.35; // a wave's phase change per pixel (rad) where its normal starts to fade
uniform float aa_hi = 1.2; // ... and where it is gone (sub-pixel waves would only shimmer)
uniform float normal_aa_iso = 0.0; // share of the isotropic footprint (#107)
uniform float rough_far = 0.75; // roughness where the wave normals have faded out
uniform float spec_far = 0.12; // specular where the wave normals have faded out
// Direct light (light() below): Lambert diffuse on the flat facets; the sun's sheen is drawn on
// the smooth filtered normal, so it reads as one soft glitter path, not whole facets going white.
uniform float crest_min_m = 0.15; // amplitude sum (m) below which the crests are not lightened
uniform float crest_full_m = 0.6; // ... and above which they are fully
uniform float shadow_strength = 0.6; // share of a shadow the opaque sea shows
uniform float sheen_strength = 0.35;
uniform float sheen_power = 60.0;
uniform float sheen_ripple = 0.5; // share of the ripple detail in the sheen's normal (WaterConfig)
// Sun sparkles on single facets (the clay look, world/clay_look.gd; 0 = off): a facet whose
// normal sits within acos(sparkle_cos) of the sun's half vector flashes as one sharp triangle.
uniform float sparkle_strength = 0.0;
uniform float sparkle_cos = 0.985;
uniform bool fog_enabled = false;
uniform float fog_density = 0.0; // Environment.fog_density (exponential)
uniform vec3 haze_color : source_color = vec3(0.624, 0.718, 0.776);
uniform float haze_start_m = 300.0;
uniform float haze_end_m = 6000.0;
uniform float haze_max = 0.85; // haze share at haze_end_m (on top of the fog)
uniform float fog_height_m = 25.0; // the sea's fog thins with height (scale height, WaterConfig)
uniform float tone_noise_m = 90.0; // large-scale tone variation size (WaterConfig)
uniform float tone_noise_amp = 0.1; // ... and strength

// Ripple detail and gust cat's-paws (#107), shading only; set by GerstnerOcean from
// WaterConfig and SeaDetail. Off (detail_layers 0, gust_enabled false) until set.
uniform sampler2D ripple_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform int detail_layers = 0;
uniform vec4 detail_layer[3]; // tile (m), direction (x, z, unit), weight
uniform float detail_stretch = 2.0; // ripples this many times longer across the wind
uniform float detail_drift_mps = 0.25;
uniform float detail_slope = 0.12;
uniform float detail_calm = 0.5;
uniform float detail_light_air_mps = 4.0;
uniform float detail_rough = 0.35;
uniform float detail_rough_amp_m = 1.5;
uniform float detail_fade_lo = 0.02;
uniform float detail_fade_hi = 0.08;
uniform bool gust_enabled = false;
uniform sampler2D gust_profile : filter_linear, repeat_disable; // gust fraction along the wind
uniform sampler2D gust_factor : filter_linear, repeat_disable; // local speed factor (islands, squalls)
uniform vec2 gust_origin = vec2(0.0);
uniform float gust_field_m = 1600.0;
uniform float gust_profile_m = 2400.0;
uniform vec2 wind_to = vec2(0.0, 1.0);
uniform float base_wind_mps = 0.0;
uniform float gust_t0 = 0.0;
uniform float catpaw_min_mps = 0.3;
uniform float catpaw_full_mps = 2.0;
uniform float catpaw_dark = 0.2;
uniform float catpaw_ripple = 1.5;
uniform float catpaw_rough = 0.25;
uniform float catpaw_patch_m = 40.0;
uniform float catpaw_cover = 0.55;

const float TWO_PI = 6.2831853;

varying vec3 v_world;
varying float v_height;
varying vec3 v_sheen_n; // view-space smooth (filtered) normal for the sun's sheen
varying float v_shadow; // how much of the shadow the sea takes (0 = none)

float water_depth(vec2 p) {
	if (depth_tex_enabled) {
		vec2 uv = (p - depth_rect.xy) / depth_rect.zw;
		if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
			return outside_depth;
		}
		return texture(depth_tex, uv).r * 655.35 - 10.0 + datum_m + tide_m;
	}
	return default_depth;
}

float shelter_at(vec2 p) {
	if (shelter_tex_enabled) {
		vec2 uv = (p - shelter_rect.xy) / shelter_rect.zw;
		if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
			return 1.0;
		}
		return texture(shelter_tex, uv).r;
	}
	return 1.0;
}

// Amplitude of wave i at p after the lagoon shelter and shallow water (Waves.displacement).
float wave_amp_at(int i, float shelter, float depth) {
	float a = wave_amp[i] * shelter;
	float wl = wave_len[i];
	if (depth < wl * 0.5) {
		a *= tanh(TWO_PI / wl * max(depth, 0.0));
	}
	return a;
}

// The displaced surface at rest point p for the near grid's vertices: displacement and normal.
void gerstner_vertex(vec2 p, out vec3 disp, out vec3 normal) {
	disp = vec3(0.0);
	vec3 tx = vec3(1.0, 0.0, 0.0);
	vec3 tz = vec3(0.0, 0.0, 1.0);
	float shelter = shelter_at(p);
	float depth = water_depth(p);
	for (int i = 0; i < 4; i++) {
		float a = wave_amp_at(i, shelter, depth);
		if (a <= 0.0) {
			continue;
		}
		vec2 d = wave_dirs[i];
		float k = wave_k[i];
		float f = k * dot(d, p) - wave_omega[i] * time + wave_phase[i];
		float h = min(steepness / (4.0 * k), a);
		float s = sin(f);
		float c = cos(f);
		disp += vec3(d.x * h * c, a * s, d.y * h * c);
		tx += vec3(-d.x * d.x * h * k * s, d.x * a * k * c, -d.x * d.y * h * k * s);
		tz += vec3(-d.x * d.y * h * k * s, d.y * a * k * c, -d.y * d.y * h * k * s);
	}
	normal = normalize(cross(tz, tx));
}

// The displaced surface's analytic normal at rest point p, once as it is (full_n) and once
// filtered (smooth_n), and the summed local wave amplitude, in one loop (#117: depth and shelter,
// sampled once, come from the caller). Filtered: each wave's slope is weighted by how well the pixel
// footprint (dpx, dpy: rest-point change per pixel) resolves it, so waves shorter than a few
// pixels fade to flat instead of aliasing (mip-style).
// normal_aa_iso (0..1) blends in the footprint's larger extent whatever the wave's direction:
// short crests running toward the camera stayed resolved far out and crossed into a lattice toward
// the horizon (#107).
void gerstner_surface(
	vec2 p, vec2 dpx, vec2 dpy, float shelter, float depth,
	out vec3 smooth_n, out vec3 full_n, out float amp_sum
) {
	vec3 tx = vec3(1.0, 0.0, 0.0);
	vec3 tz = vec3(0.0, 0.0, 1.0);
	vec3 ftx = tx;
	vec3 ftz = tz;
	amp_sum = 0.0;
	float extent = max(length(dpx), length(dpy));
	for (int i = 0; i < 4; i++) {
		float a = wave_amp_at(i, shelter, depth);
		if (a <= 0.0) {
			continue;
		}
		amp_sum += a;
		vec2 d = wave_dirs[i];
		float k = wave_k[i];
		float f = k * dot(d, p) - wave_omega[i] * time + wave_phase[i];
		float cap = steepness / (4.0 * k);
		float s = sin(f);
		float c = cos(f);
		float h = min(cap, a) * k * s;
		float v = a * k * c;
		ftx += vec3(-d.x * d.x * h, d.x * v, -d.x * d.y * h);
		ftz += vec3(-d.x * d.y * h, d.y * v, -d.y * d.y * h);
		float fp = k * (abs(dot(d, dpx)) + abs(dot(d, dpy)));
		fp = mix(fp, k * extent, normal_aa_iso);
		float w = 1.0 - smoothstep(aa_lo, aa_hi, fp);
		h = min(cap, a * w) * k * s;
		v *= w;
		tx += vec3(-d.x * d.x * h, d.x * v, -d.x * d.y * h);
		tz += vec3(-d.x * d.y * h, d.y * v, -d.y * d.y * h);
	}
	full_n = normalize(cross(ftz, ftx));
	smooth_n = normalize(cross(tz, tx));
}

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

// 0..1, two octaves, world-anchored and drifting slowly with the swell (no visible repeat).
// Each octave is turned by its own odd angle (value noise is built on a square lattice; with both
// octaves on the world axes the cells lined up into a faint grid toward the horizon, #107).
const mat2 ROT_A = mat2(vec2(0.8206, 0.5715), vec2(-0.5715, 0.8206)); // 34.85 deg
const mat2 ROT_B = mat2(vec2(-0.4425, 0.8968), vec2(-0.8968, -0.4425)); // 116.26 deg
float tone_noise(vec2 p) {
	vec2 q = (p - wave_dirs[0] * time * 0.6) / tone_noise_m;
	return 0.65 * value_noise(ROT_A * q) + 0.35 * value_noise(ROT_B * q * 2.7 + vec2(17.3, 5.1));
}

// Local 10 m wind speed at p (m/s) from the sampled wind field: the base wind with its gust
// profile slid downwind since it was sampled, times the local factor. Outside the field: base.
float local_wind(vec2 p) {
	if (!gust_enabled) {
		return base_wind_mps;
	}
	float s = dot(p - gust_origin, wind_to) - base_wind_mps * (time - gust_t0);
	float u = s / gust_profile_m + 0.5;
	float g = 0.0;
	if (u > 0.0 && u < 1.0) {
		g = texture(gust_profile, vec2(u, 0.5)).r * smoothstep(0.0, 0.05, u) * smoothstep(1.0, 0.95, u);
	}
	vec2 fuv = (p - gust_origin) / gust_field_m + 0.5;
	float f = 1.0;
	if (fuv.x > 0.0 && fuv.y > 0.0 && fuv.x < 1.0 && fuv.y < 1.0) {
		float edge = smoothstep(0.0, 0.08, min(min(fuv.x, fuv.y), min(1.0 - fuv.x, 1.0 - fuv.y)));
		f = mix(1.0, texture(gust_factor, fuv).r, edge);
	}
	return base_wind_mps * (1.0 + g) * f;
}

// 0..1 cat's-paw cover at p: where the local wind beats the base, broken into wind-driven patches
// (a gust front is a line in the wind model; on the water it arrives as a ragged band of patches).
float catpaw_at(vec2 p, float wind_mps) {
	float excess = wind_mps - base_wind_mps;
	float c = smoothstep(catpaw_min_mps, catpaw_full_mps, excess);
	if (c <= 0.0) {
		return 0.0;
	}
	vec2 q = (p - wind_to * base_wind_mps * time * 0.9) / catpaw_patch_m;
	float pn = 0.6 * value_noise(ROT_B * q) + 0.4 * value_noise(ROT_A * q * 2.3 + vec2(7.7, 3.1));
	// stronger gusts fill more of the band
	float cover = catpaw_cover * mix(0.7, 1.3, c);
	return c * smoothstep(1.0 - cover - 0.15, 1.0 - cover + 0.15, pn);
}

// Ripple slope (d height / dx, dz) from the detail layers, each faded by the pixel footprint.
// Each layer runs along its own direction (the wind turned by the layer's offset) and is
// stretched across it, so the ripples' crests lie across the wind like real wind ripples.
vec2 ripple_slope(vec2 p, float footprint_m) {
	vec2 sl = vec2(0.0);
	for (int i = 0; i < 3; i++) {
		if (i >= detail_layers) {
			break;
		}
		vec4 L = detail_layer[i];
		float w = L.w * (1.0 - smoothstep(detail_fade_lo, detail_fade_hi, footprint_m / L.x));
		if (w <= 0.0) {
			continue;
		}
		vec2 along = L.yz;
		vec2 across = vec2(along.y, -along.x);
		float drift = detail_drift_mps * (0.6 + 0.3 * float(i));
		vec2 r = p - along * drift * time;
		vec2 q = vec2(dot(r, across) / detail_stretch, dot(r, along)) / L.x;
		vec2 d = texture(ripple_tex, q).rg * 2.0 - 1.0;
		sl += w * (d.x * across / detail_stretch + d.y * along);
	}
	return sl;
}

vec3 depth_color(float d) {
	if (d >= 40.0) {
		return deep_color;
	}
	if (d >= 10.0) {
		return mix(mid_color, deep_color, (d - 10.0) / 30.0);
	}
	if (d >= 3.0) {
		return mix(shallow_color, mid_color, (d - 3.0) / 7.0);
	}
	return mix(sand_color, shallow_color, clamp(d, 0.0, 3.0) / 3.0);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (far) {
		v_height = 0.0;
		v_world = wp;
	} else {
		vec3 disp;
		vec3 normal;
		gerstner_vertex(wp.xz, disp, normal);
		VERTEX += disp;
		NORMAL = normal;
		v_height = disp.y;
		v_world = wp + disp;
	}
}

void fragment() {
	float dist = length(v_world - CAMERA_POSITION_WORLD);
	vec2 dpx = dFdx(v_world.xz);
	vec2 dpy = dFdy(v_world.xz);
	float shelter = shelter_at(v_world.xz);
	float dep = water_depth(v_world.xz);
	float local_amp; // summed local wave amplitude
	vec3 smooth_w;
	vec3 full_w;
	gerstner_surface(v_world.xz, dpx, dpy, shelter, dep, smooth_w, full_w, local_amp);
	float calm = 1.0 - smoothstep(calm_amp_lo_m, calm_amp_hi_m, local_amp);
	// 1 where the wave normals are fully resolved, 0 where they have all faded to flat.
	float detail = clamp(length(smooth_w.xz) / max(length(full_w.xz), 1e-4), 0.0, 1.0);
	vec3 n = normalize((VIEW_MATRIX * vec4(smooth_w, 0.0)).xyz);
	if (!far) {
		// Flat shading per triangle for the low-poly look, while the facets are big enough to
		// read; smaller facets blend to the filtered smooth normal (no per-pixel facet flicker).
		vec3 flat_n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		if (dot(flat_n, n) < 0.0) {
			flat_n = -flat_n;
		}
		// Calm water (lagoons, shallows, light airs) keeps a readable low-poly facet pattern:
		// the facets' tilt is exaggerated for shading only, fading out as the local sea builds.
		float gain = mix(1.0, calm_facet_gain, calm);
		vec3 up_v = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		vec3 tilt = flat_n - up_v * dot(flat_n, up_v);
		flat_n = normalize(up_v * dot(flat_n, up_v) + tilt * gain);
		// Facet size on screen from the pixel footprint's area (grazing views squash the cells
		// only one way; the larger extent alone smoothed the facets away from 50 m out).
		float facet_px = cell_m / sqrt(max(length(dpx) * length(dpy), 1e-8));
		// ... but where the cells are squashed to a couple of pixels one way (toward the horizon)
		// the facet normals' derivatives straddle triangle edges and drew the grid as a faint
		// lattice of lines in a calm (#107): those blend to the smooth normal too.
		float squash_px = cell_m / max(max(length(dpx), length(dpy)), 1e-4);
		float facet_w = smoothstep(facet_smooth_px, facet_full_px, facet_px);
		facet_w *= smoothstep(facet_min_px, facet_min_px + 2.0, squash_px);
		n = normalize(mix(n, flat_n, facet_w));
	}
	// Ripple detail and cat's-paws (#107): shading only, strength follows the local wind.
	float wind_here = local_wind(v_world.xz);
	float paw = catpaw_at(v_world.xz, wind_here);
	vec3 ripple_v = vec3(0.0);
	if (detail_layers > 0) {
		float k = mix(detail_calm, 1.0, smoothstep(0.0, detail_light_air_mps, wind_here));
		k *= mix(1.0, detail_rough, smoothstep(calm_amp_hi_m, detail_rough_amp_m, local_amp));
		k *= 1.0 + catpaw_ripple * paw;
		float fp = max(length(dpx), length(dpy));
		vec2 sl = ripple_slope(v_world.xz, fp) * detail_slope * k;
		ripple_v = (VIEW_MATRIX * vec4(-sl.x, 0.0, -sl.y, 0.0)).xyz;
		n = normalize(n + ripple_v);
	}
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	v_sheen_n = normalize((VIEW_MATRIX * vec4(smooth_w, 0.0)).xyz + ripple_v * sheen_ripple);
	float depth = dep;
	vec3 col = depth_color(depth);
	float fresnel = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 5.0);
	col = mix(col, sky_color, 0.3 * fresnel);
	// Large-scale tone variation breaks the four waves' repeat (#97, re-judge).
	float tn = tone_noise(v_world.xz);
	// fades where its cells shrink to a few pixels (toward the horizon), like the wave normals
	float tone_w = 1.0 - smoothstep(0.04, 0.15, max(length(dpx), length(dpy)) / tone_noise_m);
	col *= 1.0 + tone_noise_amp * tone_w * (tn * 2.0 - 1.0);
	float amp_sum = wave_amp[0] + wave_amp[1] + wave_amp[2] + wave_amp[3];
	// Crests lighten softly (#93: a hard 25% white cut at 0.7 x the amplitude sum drew
	// flat pale shapes that read as pasted-on decals, not foam).
	if (!far && amp_sum > 0.0) {
		// Only in a real sea: in a calm the crests of the tiny waves lit up as stray pale blobs.
		float rough = smoothstep(crest_min_m, crest_full_m, amp_sum);
		col = mix(col, vec3(1.0), 0.14 * rough * detail * smoothstep(0.55, 0.9, v_height / amp_sum) * smoothstep(0.35, 0.7, tn));
	}
	col *= 1.0 - catpaw_dark * paw;
	ALBEDO = col;
	// Clear shallow water shows the sea floor (SeabedMesh); deep water stays opaque.
	float alpha = clamp(1.0 - exp(-max(depth, 0.0) / visibility_m), alpha_min, 1.0);
	ALPHA = mix(alpha, 1.0, smoothstep(20.0, 30.0, depth));
	// Shadows: soft on the open sea, none on see-through water (the floor below takes them;
	// on both, the hull and sails cast two offset shadows).
	v_shadow = shadow_strength * smoothstep(0.85, 1.0, ALPHA);
	// 0.08 / 0.5 mirrored the sun off single flat facets as hard white triangles (#93).
	// These now only shape the sky's reflection; far off, where the wave normals have faded,
	// it spreads out instead of sparkling pixels.
	ROUGHNESS = min(mix(rough_far, 0.4, detail) + catpaw_rough * paw, 1.0);
	SPECULAR = mix(spec_far, 0.3, detail);
	// The Environment's exponential fog density plus a horizon haze, both in haze_color (the
	// background, a little darker), so the far sea melts into a clean horizon instead of ending
	// in a busy, pale band.
	// Both thin with height (exponential, scale height fog_height_m), integrated along the ray:
	// low views keep the full fog toward the horizon, a camera looking down from high up sees the
	// sea through a thin layer (a flat 15% of the bright horizon colour veiled the dark evening
	// sea grey from 80 m up).
	float dh = max(CAMERA_POSITION_WORLD.y - v_world.y, 0.0) / max(fog_height_m, 0.1);
	float path = dh > 1e-3 ? (1.0 - exp(-dh)) / dh : 1.0;
	float fog_amt = fog_enabled ? 1.0 - exp(-fog_density * dist * path) : 0.0;
	float haze = haze_max * smoothstep(haze_start_m, haze_end_m, dist * path);
	FOG = vec4(haze_color, 1.0 - (1.0 - fog_amt) * (1.0 - haze));
}

// Direct light (#97). LIGHT_COLOR carries the light's energy x PI. Only the sun's shadow
// is softened (v_shadow); an omni or spot light keeps its whole ATTENUATION, which holds its
// distance falloff (#12: without it every fragment of a cluster the light touches was lit,
// a blocky square of light on the water round a lamp).
void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float att = LIGHT_IS_DIRECTIONAL ? mix(1.0, ATTENUATION, v_shadow) : ATTENUATION;
	DIFFUSE_LIGHT += LIGHT_COLOR * att * ndl / PI;
	vec3 h = normalize(VIEW + LIGHT);
	float ndh = clamp(dot(v_sheen_n, h), 0.0, 1.0);
	float sndl = clamp(dot(v_sheen_n, LIGHT), 0.0, 1.0);
	SPECULAR_LIGHT += LIGHT_COLOR * att * sndl * sheen_strength * pow(ndh, sheen_power) / PI;
	if (sparkle_strength > 0.0 && LIGHT_IS_DIRECTIONAL) {
		float fdh = dot(NORMAL, h);
		SPECULAR_LIGHT += LIGHT_COLOR * att * ndl * sparkle_strength * smoothstep(sparkle_cos, mix(sparkle_cos, 1.0, 0.3), fdh) / PI;
	}
}
