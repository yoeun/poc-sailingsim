// Swimming in the vertex shader (ticket 29): a travelling sine wave bends the body along its
// length (mode 0: side to side, fish and sharks; mode 1: up and down, dolphins and whales), or
// the wings and flippers flap about their roots (mode 2: mantas, turtles). Meshes are
// world/wildlife/meshes/marine_mesh.gd: nose at z = -body_len / 2, tail at +body_len / 2.
// Per animal (MeshInstance3D): instance uniforms anim_phase (rad, advanced by the CPU at the
// species' beat rate) and anim_amp (0 = gliding, 1 = full beat). Fish schools (MultiMesh,
// multimesh = true) mill in the shader: INSTANCE_CUSTOM x = orbit angle at time 0 (rad),
// y = orbit radius (m), z = orbit rate (rad/s, signed), w = tail beat (rad/s); the instance
// transform places and tilts each fish's orbit around the school centre; anim_time is the
// schools' clock (s).
shader_type spatial;
render_mode cull_disabled;

uniform int mode = 0;
uniform float body_len = 1.0; // m
uniform float amp = 0.08; // at the tail (modes 0, 1, x body_len) or the wing tip (mode 2, x half_span)
uniform float waves = 0.8; // body wavelengths along the length (modes 0, 1); tip lag (mode 2, rad)
uniform float half_span = 1.0; // m, mode 2
uniform float flap_start = 0.0; // m, mode 2: |x| where the wing or flipper starts
uniform bool multimesh = false;
uniform float anim_time = 0.0;
uniform float roughness = 0.5;
uniform float specular = 0.4;

instance uniform float anim_phase = 0.0;
instance uniform float anim_amp = 1.0;

vec3 bend(vec3 v, float ph, float a) {
	if (mode == 2) {
		float w = clamp((abs(v.x) - flap_start) / max(half_span - flap_start, 1e-4), 0.0, 1.0);
		v.y += a * amp * half_span * w * w * sin(ph - waves * w);
		return v;
	}
	float s = clamp(v.z / body_len + 0.5, 0.0, 1.0);
	float env = mix(0.12, 1.0, s * s);
	float d = a * amp * body_len * env * sin(ph - TAU * waves * s);
	if (mode == 1) {
		v.y += d;
	} else {
		v.x += d;
	}
	return v;
}

void vertex() {
	if (multimesh) {
		vec4 c = INSTANCE_CUSTOM;
		float ang = c.x + anim_time * c.z;
		vec3 v = bend(VERTEX, anim_time * c.w + c.x * 5.0, 1.0);
		vec3 centre = vec3(cos(ang), 0.04 * sin(2.0 * ang + c.x), sin(ang)) * c.y;
		vec3 fwd = normalize(vec3(-sin(ang), 0.0, cos(ang)) * sign(c.z));
		vec3 zb = -fwd;
		vec3 xb = normalize(cross(vec3(0.0, 1.0, 0.0), zb));
		VERTEX = xb * v.x + vec3(0.0, 1.0, 0.0) * v.y + zb * v.z + centre;
	} else {
		VERTEX = bend(VERTEX, anim_phase, anim_amp);
	}
}

void fragment() {
	// Flat shaded (low-poly look): face normal from screen-space derivatives.
	vec3 nrm = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(nrm, VIEW) < 0.0) {
		nrm = -nrm;
	}
	NORMAL = nrm;
	ALBEDO = COLOR.rgb;
	ROUGHNESS = roughness;
	SPECULAR = specular;
}
