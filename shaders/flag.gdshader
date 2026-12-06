// Flag cloth (tickets 27, 73): the flag mesh lies in the node's XY plane, hoist along x = 0, fly
// toward +x (0..flag_w), y from 0 down to -flag_h. The node is turned so +x points downwind;
// here the flag droops toward the hoist in light air (lift 0..1) and travelling waves run along
// it with phase advanced by the CPU (frequency grows with apparent wind speed). Ticket 73: two
// waves, the second shorter and skewed down the cloth, plus a flutter at the fly end, so the
// cloth ripples and streams instead of swinging as a stiff block; the fly end is pulled in a
// little as the ripples take up cloth.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 flag_color : source_color = vec3(0.8, 0.1, 0.12);
uniform float flag_w = 0.6;
uniform float flag_h = 0.4;
uniform float lift = 1.0;
uniform float phase = 0.0; // cycles
uniform float amp = 0.1; // m at the fly end
uniform float waves_along = 1.3; // wavelengths of the main ripple along the flag
uniform float ripple_amp = 0.35; // second ripple's amplitude, share of amp
uniform float flutter_amp = 0.04; // m, fast flutter at the fly end

void vertex() {
	float u = clamp(VERTEX.x / flag_w, 0.0, 1.0);
	float v = clamp(-VERTEX.y / max(flag_h, 1e-3), 0.0, 1.0);
	float tp = 6.2831853 * phase;
	float k = 6.2831853 * waves_along;
	float env = u * (0.35 + 0.65 * u);
	float wave = amp * env * sin(tp - k * u + 0.6 * v);
	wave += amp * ripple_amp * env * sin(2.3 * tp - 2.1 * k * u - 2.0 * v + 1.3);
	wave += flutter_amp * smoothstep(0.7, 1.0, u) * sin(5.1 * tp - 9.0 * v) * lift;
	float x = VERTEX.x * (1.0 - 0.08 * lift * u * u);
	float y = VERTEX.y - 0.25 * amp * u * u * sin(tp - k * u + 1.5);
	float droop = (1.0 - lift) * 1.45; // rad, near vertical when calm
	vec2 xy = vec2(x * cos(droop) + y * sin(droop), -x * sin(droop) + y * cos(droop));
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
