// Horizon haze (ticket 72): a band of the fog colour just above the horizon, on a camera-centred
// open cylinder (HorizonHaze), so the sea ends under a soft hazy glow instead of meeting a flat
// sky at a hard line. Fully opaque-coloured at the horizon, fading out band_deg above it.
shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 haze_color : source_color = vec3(0.624, 0.718, 0.776);
uniform float strength = 0.6; // alpha at the horizon
uniform float band_deg = 3.0; // the haze is gone this far above the horizon

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 d = normalize(v_world - CAMERA_POSITION_WORLD);
	float e = degrees(asin(clamp(d.y, -1.0, 1.0)));
	float t = clamp(e / band_deg, 0.0, 1.0);
	ALBEDO = haze_color;
	ALPHA = strength * (1.0 - t) * (1.0 - t);
}
