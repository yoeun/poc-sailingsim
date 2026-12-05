// FFT ocean surface (ticket 45). Adapted from GodotOceanWaves' water.gdshader (MIT, Ethan
// Truong; addons/ocean_waves/PINNED.txt): same displacement/normal cascades, GGX lighting and
// bicubic normal filtering. Changes: plain (not global) uniforms, the tile turned by tile_rot
// to Waves.sea_dir, waves shrink over shallow water and in lagoons (depth_tex, shelter_tex,
// ticket 54), our depth colours, see-through shallow water.
// Displacement at world rest point p must match FftBackend.full_displacement(p).
shader_type spatial;
render_mode world_vertex_coords, shadows_disabled, cull_disabled, depth_draw_always;

#define MAX_CASCADES 8
#define REFLECTANCE 0.02

uniform vec3 water_color : source_color = vec3(0.035, 0.22, 0.33);
uniform vec3 foam_color : source_color = vec3(0.73, 0.67, 0.62);
uniform vec3 shallow_color : source_color = vec3(0.310, 0.820, 0.773); // #4fd1c5, 3 m
uniform vec3 sand_color : source_color = vec3(0.902, 0.847, 0.659); // #e6d8a8, 0 m
uniform float roughness : hint_range(0.0, 1.0) = 0.65;
uniform float normal_strength : hint_range(0.0, 1.0) = 1.0;
uniform float falloff_start_m = 250.0; // displacement fades beyond this distance from the camera

uniform uint num_cascades = 0u;
uniform vec4 map_scales[MAX_CASCADES]; // 1 / tile (x, z), displacement scale, normal scale
uniform vec2 tile_rot = vec2(1.0, 0.0); // (cos, sin) of FftBackend.tile_angle()
uniform sampler2DArray displacements : repeat_enable, filter_linear;
uniform sampler2DArray normals : repeat_enable, filter_linear;

uniform float peak_wavelength_m = 40.0; // shallow damping uses the peak wave
uniform float default_depth = 50.0;
uniform bool depth_tex_enabled = false;
uniform sampler2D depth_tex : filter_linear, repeat_disable;
uniform vec4 depth_rect = vec4(0.0, 0.0, 1.0, 1.0); // x, z, width, height (m)
uniform float outside_depth = 60.0; // beyond depth_rect (Seabed.OUTSIDE_DEPTH_M)
uniform float datum_m = 0.0; // LAT below MSL; depth_tex (R16): r * 655.35 = depth below LAT + 10 m
uniform float tide_m = 0.0; // tide above MSL (ticket 39)
uniform bool shelter_tex_enabled = false;
uniform sampler2D shelter_tex : filter_linear, repeat_disable; // lagoon shelter, 0..1
uniform vec4 shelter_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float visibility_m = 12.0; // shallow water is see-through (WaterConfig.visibility_m)

varying float wave_height;
varying float foam_factor;
varying float fresnel;
varying float depth_m;

vec2 to_tile(vec2 p) {
	return vec2(tile_rot.x * p.x - tile_rot.y * p.y, tile_rot.y * p.x + tile_rot.x * p.y);
}

vec2 to_world(vec2 v) {
	return vec2(tile_rot.x * v.x + tile_rot.y * v.y, -tile_rot.y * v.x + tile_rot.x * v.y);
}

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

float shallow_factor(float d) {
	if (d >= peak_wavelength_m * 0.5) {
		return 1.0;
	}
	return tanh(6.2831853 / peak_wavelength_m * max(d, 0.0));
}

void vertex() {
	vec2 p = VERTEX.xz;
	UV = to_tile(p);
	depth_m = water_depth(p);
	float fade = min(exp(-(length(p - CAMERA_POSITION_WORLD.xz) - falloff_start_m) * 0.007), 1.0);
	vec3 d = vec3(0.0);
	for (uint i = 0u; i < num_cascades; ++i) {
		vec4 s = map_scales[i];
		d += texture(displacements, vec3(UV * s.xy, float(i))).xyz * s.z;
	}
	d.xz = to_world(d.xz);
	d *= fade * shallow_factor(depth_m) * shelter_at(p);
	VERTEX += d;
	wave_height = d.y;
}

vec4 cubic_weights(float a) {
	float a2 = a * a;
	float a3 = a2 * a;
	float w0 = -a3 + a2 * 3.0 - a * 3.0 + 1.0;
	float w1 = a3 * 3.0 - a2 * 6.0 + 4.0;
	float w2 = -a3 * 3.0 + a2 * 3.0 + a * 3.0 + 1.0;
	float w3 = a3;
	return vec4(w0, w1, w2, w3) / 6.0;
}

vec4 texture_bicubic(in sampler2DArray samp, in vec3 uvw) {
	vec2 dims = vec2(textureSize(samp, 0).xy);
	vec2 dims_inv = 1.0 / dims;
	uvw.xy = uvw.xy * dims + 0.5;
	vec2 fuv = fract(uvw.xy);
	vec4 wx = cubic_weights(fuv.x);
	vec4 wy = cubic_weights(fuv.y);
	vec4 g = vec4(wx.xz + wx.yw, wy.xz + wy.yw);
	vec4 h = (vec4(wx.yw, wy.yw) / g + vec2(-1.5, 0.5).xyxy + floor(uvw.xy).xxyy) * dims_inv.xxyy;
	vec2 w = g.xz / (g.xz + g.yw);
	return mix(
		mix(texture(samp, vec3(h.yw, uvw.z)), texture(samp, vec3(h.xw, uvw.z)), w.x),
		mix(texture(samp, vec3(h.yz, uvw.z)), texture(samp, vec3(h.xz, uvw.z)), w.x), w.y);
}

void fragment() {
	float map_size = float(textureSize(normals, 0).x);
	float dist = length(VERTEX); // view space: distance to the camera
	vec3 grad = vec3(0.0);
	for (uint i = 0u; i < num_cascades; ++i) {
		vec4 s = map_scales[i];
		vec3 coords = vec3(UV * s.xy, float(i));
		float ppm = map_size * min(s.x, s.y);
		grad += mix(texture_bicubic(normals, coords), texture(normals, coords), min(1.0, ppm * 0.1)).xyw
				* vec3(s.ww, 1.0);
	}
	float shallow = shallow_factor(depth_m);
	foam_factor = smoothstep(0.0, 1.0, grad.z * 0.75) * exp(-dist * 0.0075) * shallow;
	vec2 g = to_world(grad.xy) * shallow;
	vec3 base = water_color;
	if (depth_m < 10.0) {
		base = mix(mix(sand_color, shallow_color, clamp(depth_m, 0.0, 3.0) / 3.0), water_color,
				clamp((depth_m - 3.0) / 7.0, 0.0, 1.0));
	}
	ALBEDO = mix(base, foam_color, foam_factor);
	// Clear shallow water shows the sea floor (SeabedMesh); deep water stays opaque.
	float alpha = clamp(1.0 - exp(-max(depth_m, 0.0) / visibility_m), 0.35, 1.0);
	ALPHA = mix(alpha, 1.0, smoothstep(20.0, 30.0, depth_m));
	g *= mix(0.015, normal_strength, exp(-dist * 0.0175));
	NORMAL = (VIEW_MATRIX * vec4(normalize(vec3(-g.x, 1.0, -g.y)), 0.0)).xyz;
	fresnel = mix(pow(1.0 - dot(VIEW, NORMAL), 5.0 * exp(-2.69 * roughness))
			/ (1.0 + 22.7 * pow(roughness, 1.5)), 1.0, REFLECTANCE);
	ROUGHNESS = (1.0 - fresnel) * foam_factor + 0.4;
}

float smith_masking_shadowing(in float cos_theta, in float alpha) {
	float a = cos_theta / (alpha * sqrt(1.0 - cos_theta * cos_theta));
	float a_sq = a * a;
	return a < 1.6 ? (1.0 - 1.259 * a + 0.396 * a_sq) / (3.535 * a + 2.181 * a_sq) : 0.0;
}

float ggx_distribution(in float cos_theta, in float alpha) {
	float a_sq = alpha * alpha;
	float d = 1.0 + (a_sq - 1.0) * cos_theta * cos_theta;
	return a_sq / (PI * d * d);
}

void light() {
	vec3 halfway = normalize(LIGHT + VIEW);
	float dot_nl = max(dot(NORMAL, LIGHT), 2e-5);
	float dot_nv = max(dot(NORMAL, VIEW), 2e-5);
	float light_mask = smith_masking_shadowing(roughness, dot_nv);
	float view_mask = smith_masking_shadowing(roughness, dot_nl);
	float microfacet = ggx_distribution(dot(NORMAL, halfway), roughness);
	float geo = 1.0 / (1.0 + light_mask + view_mask);
	SPECULAR_LIGHT += fresnel * microfacet * geo / (4.0 * dot_nv + 0.1) * ATTENUATION;
	const vec3 sss_modifier = vec3(0.9, 1.15, 0.85);
	float sss_height = 1.0 * max(0.0, wave_height + 2.5) * pow(max(dot(LIGHT, -VIEW), 0.0), 4.0)
			* pow(0.5 - 0.5 * dot(LIGHT, NORMAL), 3.0);
	float sss_near = 0.5 * pow(dot_nv, 2.0);
	float lambertian = 0.5 * dot_nl;
	DIFFUSE_LIGHT += mix((sss_height + sss_near) * sss_modifier / (1.0 + light_mask) + lambertian,
			foam_color, foam_factor) * (1.0 - fresnel) * ATTENUATION * LIGHT_COLOR;
}
