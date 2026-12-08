// Reef surf band (ticket 66): a ragged white foam strip along the ocean side of an atoll's reef.
// UV.x runs along the ring (metres / 40), UV.y across the band (0 inside, 1 outside). COLOR.a is
// the strip's own opacity, COLOR.r the pulse phase (0..1) and COLOR.g the pulse period (6-9 s,
// stored as (period - 6) / 3). The band fades out on the lee side (the outward direction facing
// away from the wind) when the true wind is under lee_cut_kn.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec2 wind_from = vec2(0.0, -1.0); // world x, z: the direction the wind comes FROM
uniform float tws_kn = 12.0;
uniform float lee_cut_kn = 8.0;
uniform float scroll_mps = 0.35; // foam drifting across the band
uniform float pulse_amp = 0.3;
uniform float time_s = 0.0; // sim seconds (Clock), set by SurfBand
uniform vec3 foam_color : source_color = vec3(0.97, 0.98, 1.0);

varying float v_alpha;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 c = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec2 out_dir = normalize(w.xz - c.xz);
	float windward = dot(out_dir, normalize(wind_from));
	float lee = smoothstep(0.15, -0.25, windward); // 1 deep in the lee
	float calm = 1.0 - smoothstep(lee_cut_kn - 1.0, lee_cut_kn + 1.0, tws_kn);
	float period = 6.0 + COLOR.g * 3.0;
	float pulse = 1.0 - pulse_amp * (0.5 + 0.5 * sin(6.2831853 * (time_s / period + COLOR.r)));
	v_alpha = COLOR.a * pulse * (1.0 - lee * calm);
}

void fragment() {
	float across = UV.y;
	float edge = smoothstep(0.0, 0.2, across) * (1.0 - smoothstep(0.8, 1.0, across));
	float streak = 0.75 + 0.25 * sin((UV.x * 9.0 + across * 3.0) - time_s * scroll_mps * 4.0);
	ALBEDO = foam_color;
	ALPHA = clamp(v_alpha * edge * streak * 1.3, 0.0, 1.0);
}
