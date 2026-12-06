// Foam for the wake ribbon and the bow wave (tickets 27, 73). Alpha blended (not additive), no
// shadows cast. COLOR.a carries the per-vertex foam alpha; UV.x runs across the ribbon (0..1),
// UV.y along it in metres. Two scrolling noise octaves break the foam into soft, smoothly
// thinning lace as the alpha fades (no posterized bands).
// Lit by the scene and fogged (ticket 73): the foam is a rough, upward-facing white surface, so
// the sun, moon and ambient light set by Celestial and Weather light it like the sea it lies on,
// and at night it is a faint moonlit grey, not the daytime white.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, diffuse_lambert, specular_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec3 foam_color : source_color = vec3(0.78, 0.8, 0.82); // lit by the sun this reads white
uniform float tint = 1.0; // WakeTrail.night_tint(): 1 by day, lower at night
uniform float noise_scale = 0.12; // texture repeats per metre
uniform float scroll_speed = 0.04; // texture units per second
uniform float edge_soft = 0.22; // breakup threshold softness (no hard popping edges)
uniform float opacity = 0.7; // foam alpha at full strength in the middle of the ribbon
uniform float edge_feather = 0.45; // share of the half width that fades to the ribbon's edges
// The ribbon samples the sea height on a coarse grid, so the wave facets in between could rise
// through it and cut the foam into chunks (ticket 72). Drawing it this far toward the camera
// keeps it on top of the sea it rides.
uniform float ride_bias_m = 0.4;

varying vec3 v_up; // world up in view space (the foam lies flat on the sea)

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - wp);
	VERTEX += (inverse(MODEL_MATRIX) * vec4(to_cam * ride_bias_m, 0.0)).xyz;
	v_up = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec2 p = vec2(UV.x * 3.0, UV.y) * noise_scale;
	float n1 = texture(noise_tex, p + vec2(TIME * scroll_speed, 0.0)).r;
	float n2 = texture(noise_tex, p * 2.3 - vec2(0.0, TIME * scroll_speed * 1.7)).r;
	float n = n1 * 0.65 + n2 * 0.35;
	float a = COLOR.a;
	// Thicker foam in the middle of the ribbon, feathered softly at both edges.
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float edge = smoothstep(0.0, edge_feather, across);
	// As the alpha fades, the threshold rises, so the foam thins into lace.
	float thr = mix(0.75, 0.3, a);
	float foam = smoothstep(thr - edge_soft, thr + edge_soft, n * (0.65 + 0.35 * edge));
	NORMAL = v_up;
	ALBEDO = foam_color * tint;
	ROUGHNESS = 1.0;
	ALPHA = clamp(opacity * a * edge * (0.3 + 0.7 * foam), 0.0, 1.0);
}
