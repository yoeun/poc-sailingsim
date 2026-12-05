// Stand-in water for the island preview only: tints by depth so the shallows read turquoise.
// The real water comes from the boat/water prototype.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.38, 0.90, 0.86);
uniform vec3 mid_color : source_color = vec3(0.08, 0.68, 0.76);
uniform vec3 deep_color : source_color = vec3(0.02, 0.27, 0.50);
uniform vec3 foam_color : source_color = vec3(1.0);
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	v.xyz /= v.w;
	vec3 floor_w = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
	vec3 surf_w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float depth = max(surf_w.y - floor_w.y, 0.0);
	vec3 col = mix(shallow_color, mid_color, smoothstep(0.0, 3.5, depth));
	col = mix(col, deep_color, smoothstep(3.5, 14.0, depth));
	float foam = 1.0 - smoothstep(0.02, 0.22, depth);
	ALBEDO = mix(col, foam_color, foam * 0.85);
	ALPHA = max(clamp(0.24 + depth * 0.1, 0.24, 0.95), foam * 0.9);
	ROUGHNESS = 0.15;
	SPECULAR = 0.25;
}
