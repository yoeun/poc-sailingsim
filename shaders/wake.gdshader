// Foam for the wake ribbon and the bow wave (ticket 27). Alpha blended (not additive),
// unshaded, no shadows. COLOR.a carries the per-vertex foam alpha; UV.x runs across the
// ribbon (0..1), UV.y along it in metres. A scrolling noise texture breaks the foam up into
// flat low-poly patches that thin out as the alpha fades.
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec3 foam_color : source_color = vec3(0.95, 0.97, 0.98);
uniform float noise_scale = 0.12; // texture repeats per metre
uniform float scroll_speed = 0.04; // texture units per second
uniform float edge_soft = 0.2; // breakup threshold softness (no hard popping edges)
uniform float cells = 6.0; // posterize steps: flat, low-poly looking patches
// The ribbon samples the sea height once per point on its centre line, so the wave facets in
// between rose through it and cut the foam into a jagged zigzag of chunks (ticket 72). Drawing
// it this far toward the camera keeps it on top of the sea it rides.
uniform float ride_bias_m = 0.4;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - wp);
	VERTEX += (inverse(MODEL_MATRIX) * vec4(to_cam * ride_bias_m, 0.0)).xyz;
}

void fragment() {
	vec2 p = vec2(UV.x * 3.0, UV.y) * noise_scale;
	float n1 = texture(noise_tex, p + vec2(TIME * scroll_speed, 0.0)).r;
	float n2 = texture(noise_tex, p * 2.3 - vec2(0.0, TIME * scroll_speed * 1.7)).r;
	float n = floor((n1 * 0.65 + n2 * 0.35) * cells + 0.5) / cells;
	float a = COLOR.a;
	// Thicker foam in the middle of the ribbon, feathered at both edges.
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float edge = smoothstep(0.0, 0.35, across);
	// As the alpha fades, the threshold rises, so the foam breaks into patches.
	float thr = mix(0.8, 0.35, a);
	float foam = smoothstep(thr - edge_soft, thr + edge_soft, n * (0.6 + 0.4 * edge));
	ALBEDO = foam_color;
	ALPHA = clamp(0.75 * a * edge * (0.25 + 0.75 * foam), 0.0, 1.0);
}
