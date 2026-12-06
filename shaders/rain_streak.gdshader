// Rain drops (ticket 16): a thin quad stretched along the fall direction (world space, set from
// the apparent wind each frame), facing the camera around that axis. White with a soft fade at
// both ends. Unshaded (a drop is too thin to light), tinted by the light of the day and fogged.
// The mesh is a quad whose UV.y runs 0..1 along the drop (QuadMesh with a centre offset).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform vec3 fall_dir = vec3(0.0, -1.0, 0.0); // unit, world space
uniform float length_m = 0.6;
uniform float width_m = 0.02;
uniform float alpha = 0.35;
uniform float tint = 1.0; // light of the day: 1 by day, lower at night

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz; // the particle's position
	vec3 axis = normalize(fall_dir);
	vec3 side = normalize(cross(axis, CAMERA_POSITION_WORLD - c));
	vec3 wp = c + axis * (VERTEX.y * length_m) + side * (VERTEX.x * width_m);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
}

void fragment() {
	ALBEDO = vec3(tint);
	ALPHA = alpha * sin(clamp(UV.y, 0.0, 1.0) * 3.14159265);
}
