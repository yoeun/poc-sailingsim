// Seabird wing flap (ticket 28). Wing vertices carry UV.x = distance from the shoulder along
// the span (0 on the body) and UV.y = the shoulder height. Each wing turns about its shoulder
// (inner arm) and again at the elbow (hand, lagging). Per instance (MultiMesh custom data):
// x = flap phase (rad, advanced by the CPU), y = flapping 0..1 (0 = gliding, wings held in
// a slight dihedral), z = fade 0..1 (dithered, so the birds stay in the opaque pass).
shader_type spatial;
render_mode cull_disabled;

uniform float wing_root = 0.05; // m from the centre line to the shoulder
uniform float wing_elbow = 0.25; // m from the shoulder to the elbow
uniform float flap_amp = 0.6; // rad at the shoulder
uniform float hand_amp = 0.3; // rad at the elbow
uniform float hand_lag = 0.7; // rad of phase
uniform float glide_dihedral = 0.08; // rad
uniform float glide_hand = -0.05; // rad
// Ticket 74: faces turned to the sea are shaded down to this, so a bird seen from below reads as
// a clear silhouette against the bright sky.
uniform float underside_shade = 0.45;

varying float v_fade;

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	v_fade = c.z;
	float d = UV.x;
	if (d > 0.0) {
		float s = sign(VERTEX.x);
		float th1 = mix(glide_dihedral, flap_amp * sin(c.x), c.y);
		float th2 = mix(glide_hand, hand_amp * sin(c.x - hand_lag), c.y);
		float inner = min(d, wing_elbow);
		float outer = max(d - wing_elbow, 0.0);
		vec2 p = inner * vec2(cos(th1), sin(th1)) + outer * vec2(cos(th1 + th2), sin(th1 + th2));
		VERTEX.x = s * (wing_root + p.x);
		VERTEX.y = UV.y + p.y;
	}
}

void fragment() {
	if (v_fade < 0.999) {
		float n = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (n >= v_fade) {
			discard;
		}
	}
	// Flat shaded (low-poly look): face normal from screen-space derivatives.
	vec3 nrm = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(nrm, VIEW) < 0.0) {
		nrm = -nrm;
	}
	NORMAL = nrm;
	float down = -(INV_VIEW_MATRIX * vec4(nrm, 0.0)).y;
	ALBEDO = COLOR.rgb * mix(1.0, underside_shade, smoothstep(0.0, 0.7, down));
	ROUGHNESS = 0.9;
}
