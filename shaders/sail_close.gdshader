// Close-up sail cloth (ticket 33): luff curl along the front 15% of the sail (amplitude by the
// luff factor) and leech flutter on the back 10% (when AoA > 20 deg or luffing). UV.x runs
// from the luff (0) to the leech (1), UV.y from the foot (0) to the head (1). Vertex colour is
// the cloth colour; flat shaded from screen-space derivatives, double sided.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform float luff_amount = 0.0;
uniform float flutter_amount = 0.0;
uniform vec3 lee_dir = vec3(1.0, 0.0, 0.0);
uniform float sim_time = 0.0;
uniform float curl_m = 0.14;
uniform float flutter_m = 0.05;

const float LUFF_BAND = 0.15;
const float LEECH_BAND = 0.10;

void vertex() {
	float u = UV.x;
	float v = UV.y;
	// Luff curl: the front of the sail backs to windward in a travelling bulge; zero on the
	// stay itself and at the back of the band.
	float band = u < LUFF_BAND ? sin(PI * u / LUFF_BAND) : 0.0;
	float wave = 0.65 + 0.35 * sin(TAU * (2.2 * sim_time - v * 3.0));
	float curl = -luff_amount * curl_m * band * wave;
	// Leech flutter: fast small ripple growing toward the free edge, not at the head or foot.
	float edge = smoothstep(1.0 - LEECH_BAND, 1.0, u) * sin(PI * clamp(v, 0.0, 1.0));
	float flut = flutter_amount * flutter_m * edge * sin(TAU * (7.0 * sim_time - v * 6.0));
	VERTEX += lee_dir * (curl + flut);
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VERTEX) > 0.0) {
		n = -n;
	}
	NORMAL = n;
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.85;
}
