// Flag cloth (ticket 27): the flag mesh lies in the node's XY plane, hoist along x = 0, fly
// toward +x (0..flag_w), y from 0 down to -flag_h. The node is turned so +x points downwind;
// here the flag droops toward the hoist in light air (lift 0..1) and a travelling wave runs
// along it with phase advanced by the CPU (frequency grows with apparent wind speed).
shader_type spatial;
render_mode cull_disabled;

uniform vec3 flag_color : source_color = vec3(0.8, 0.1, 0.12);
uniform float flag_w = 0.6;
uniform float lift = 1.0;
uniform float phase = 0.0; // cycles
uniform float amp = 0.1; // m at the fly end

void vertex() {
	float u = clamp(VERTEX.x / flag_w, 0.0, 1.0);
	float droop = (1.0 - lift) * 1.45; // rad, near vertical when calm
	vec2 xy = vec2(VERTEX.x * cos(droop) + VERTEX.y * sin(droop),
			-VERTEX.x * sin(droop) + VERTEX.y * cos(droop));
	float wave = amp * u * sin(6.2831853 * phase - 4.0 * u);
	VERTEX = vec3(xy, VERTEX.z + wave);
}

void fragment() {
	// Flat shaded (low-poly look): face normal from screen-space derivatives.
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	ALBEDO = flag_color;
	ROUGHNESS = 0.9;
}
