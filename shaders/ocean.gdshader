shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// Each wave: xy = direction, z = amplitude (m), w = wavelength (m).
// Must match scripts/waves.gd.
uniform vec4 wave_a;
uniform vec4 wave_b;
uniform vec4 wave_c;
uniform vec4 wave_d;
uniform float steepness = 0.55;
uniform float t = 0.0;
uniform float amp_ref = 0.6;
uniform vec3 deep_color : source_color = vec3(0.02, 0.33, 0.52);
uniform vec3 shallow_color : source_color = vec3(0.12, 0.66, 0.72);
uniform vec3 foam_color : source_color = vec3(0.92, 0.97, 1.0);

varying float v_height;

vec3 gerstner(vec4 w, vec2 p) {
	float A = w.z;
	if (A <= 0.0001) {
		return vec3(0.0);
	}
	vec2 d = normalize(w.xy);
	float k = 6.2831853 / w.w;
	float c = sqrt(9.81 / k);
	float f = k * (dot(d, p) - c * t);
	float h = min(steepness / (k * 4.0), A);
	return vec3(d.x * h * cos(f), A * sin(f), d.y * h * cos(f));
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 disp = gerstner(wave_a, wp.xz) + gerstner(wave_b, wp.xz)
			+ gerstner(wave_c, wp.xz) + gerstner(wave_d, wp.xz);
	VERTEX += disp;
	v_height = disp.y;
}

void fragment() {
	// Flat shading per triangle for the low poly look.
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	float hn = clamp(v_height / (amp_ref * 2.0) * 0.5 + 0.5, 0.0, 1.0);
	vec3 col = mix(deep_color, shallow_color, hn * 0.7);
	col = mix(col, foam_color, smoothstep(0.85, 1.0, hn) * 0.55);
	ALBEDO = col;
	ROUGHNESS = 0.35;
	SPECULAR = 0.45;
}
