// Squall rain curtain (ticket 17): a ring of tall quads from the cloud base to the water, drawn
// as dark grey vertical streaks that fade in under the cloud, thin a little at the sea and soften at
// the silhouette (where the ring is seen edge-on). UV.x runs once round each ring (the inner ring is shifted), UV.y is
// 0 at the cloud base and 1 at the water. Unshaded and not fogged (a squall must read as a dark
// cell from afar, through the rain's fog), tinted by the light of the day.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform vec3 color : source_color = vec3(0.2, 0.24, 0.28);
uniform float alpha = 0.7; // two rings overlap: each is a little lighter
uniform float tint = 1.0; // light of the day: 1 by day, lower at night
uniform float streaks = 260.0; // streak periods round the whole ring

void fragment() {
	float s = 0.5 + 0.5 * sin(UV.x * streaks * 6.2831853 + sin(UV.x * 910.0 + UV.y * 5.0) * 1.7);
	float streak = mix(0.5, 1.0, s * s);
	float patch = 0.7 + 0.3 * sin(UV.x * 6.2831853 * 7.0 + 1.3) * sin(UV.x * 6.2831853 * 3.0);
	float top = smoothstep(0.0, 0.1, UV.y);
	float bottom = 1.0 - 0.25 * smoothstep(0.6, 1.0, UV.y);
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = color * tint;
	ALPHA = alpha * streak * patch * top * bottom * smoothstep(0.0, 0.55, facing);
}
