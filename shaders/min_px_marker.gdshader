// A far-off object's stand-in (ticket 35: the dan buoy's flag): a camera-facing dot of `color`
// that never draws smaller than min_px on screen. It fades in only once the real object (size_m
// across) would be smaller than that, so up close the model shows alone, and fades out toward
// fade_end_m.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform vec3 color : source_color = vec3(1.0, 0.4, 0.05);
uniform float size_m = 0.4;
uniform float min_px = 3.0;
uniform float toward_cam_m = 0.3;
uniform float fade_end_m = 2200.0;

varying float v_a;
varying vec2 v_uv;

void vertex() {
	v_uv = VERTEX.xy * 2.0;
	vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float dist = length(center);
	float px_m = 2.0 * dist / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float diam = min_px * px_m;
	v_a = smoothstep(size_m * 0.7, size_m * 1.2, diam);
	v_a *= 1.0 - smoothstep(fade_end_m * 0.85, fade_end_m, dist);
	center += normalize(-center) * min(toward_cam_m, dist * 0.5);
	VERTEX = center + vec3(VERTEX.xy * diam, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float r = length(v_uv);
	ALBEDO = color;
	ALPHA = v_a * (1.0 - smoothstep(0.75, 1.0, r));
}
