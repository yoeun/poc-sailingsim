// A rain ring on the water (ticket 16): a thin ring on a flat quad (UV 0..1), fading with its
// age (INSTANCE_CUSTOM.x, 0 at birth, 1 at the end of its life). Unshaded, fogged.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform float alpha = 0.55;
uniform float tint = 1.0; // light of the day

varying float v_age;

void vertex() {
	v_age = INSTANCE_CUSTOM.x;
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float ring = smoothstep(0.55, 0.8, d) * (1.0 - smoothstep(0.82, 1.0, d));
	ALBEDO = vec3(tint);
	ALPHA = ring * (1.0 - v_age) * alpha;
}
