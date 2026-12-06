// Low-poly 3D cloud puffs (ticket 15): flat shaded, lit by the sun's colour on the side that
// faces it, a cool shade on the other, and an unshaded rim light when the sun is behind the
// cloud. Not fogged (the sea haze lies far below them). Driven by world/sky/clouds3d.gd.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, fog_disabled;

uniform vec3 lit_color : source_color = vec3(0.96, 0.97, 0.98);
uniform vec3 shade_color : source_color = vec3(0.62, 0.68, 0.8);
uniform vec3 rim_color : source_color = vec3(1.0, 0.95, 0.85);
uniform vec3 sun_dir = vec3(0.0, 0.7, 0.7);  // world, towards the sun
uniform float rim_strength = 1.0;

varying vec3 world_normal;

void vertex() {
	world_normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 to_cam = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float l = dot(n, normalize(sun_dir));
	// four flat bands so each facet reads as a low-poly plane
	float band = floor(clamp(l * 0.5 + 0.55, 0.0, 1.0) * 3.999) / 3.0;
	vec3 col = mix(shade_color, lit_color, band);
	float facing = clamp(dot(n, to_cam), 0.0, 1.0);
	float behind = smoothstep(0.0, 0.7, dot(normalize(sun_dir), -to_cam));
	col += rim_color * pow(1.0 - facing, 2.5) * behind * rim_strength;
	ALBEDO = col;
}
