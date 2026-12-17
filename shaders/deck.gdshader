// Deck and coachroof (#6): the vertex colour, matte, with a fine moulded non-skid diamond
// pattern on the walking surfaces (faces that point up in boat space); planks = 1 draws teak
// planks along the boat with dark caulking instead (cockpit seats and sole). The pattern fades
// to its average tone where it would be finer than a pixel, so it never shimmers.
shader_type spatial;
render_mode cull_disabled;

uniform float pitch_m = 0.08;  // diamond spacing
uniform float groove_dark = 0.2;  // how much darker the grooves between the diamonds are
uniform float groove_share = 0.25;  // share of each cell the groove takes
uniform float rough = 0.92;
uniform float spec = 0.25;
uniform bool planks = false;
uniform float plank_m = 0.07;  // plank width
uniform float caulk_share = 0.1;  // share of a plank the caulking seam takes
uniform float caulk_dark = 0.6;

varying vec3 local_pos;
varying float up_face;

void vertex() {
	local_pos = VERTEX;
	up_face = smoothstep(0.55, 0.85, abs(NORMAL.y));  // flat() boxes may wind either way
}

void fragment() {
	float shade;
	float grain = 0.0;
	if (planks) {
		float u = local_pos.x / plank_m;
		float wp = fwidth(u);
		float d = abs(fract(u) - 0.5) * 2.0;  // 0 mid-plank, 1 at the seam
		float seam = smoothstep(1.0 - caulk_share - 2.0 * wp, 1.0 - caulk_share + 2.0 * wp, d);
		float detail_p = clamp(1.5 - wp * 2.0, 0.0, 1.0);
		grain = 0.04 * sin(local_pos.z * 37.0 + floor(u) * 2.3) * detail_p;
		shade = mix(caulk_share, seam, detail_p) * caulk_dark * up_face;
	} else {
		vec2 q = vec2(local_pos.x + local_pos.z, local_pos.x - local_pos.z) / pitch_m;
		vec2 f = abs(fract(q) - 0.5);
		float edge = max(f.x, f.y);
		float w = fwidth(q.x) + fwidth(q.y);
		float lo = 0.5 - groove_share * 0.5;
		float groove = smoothstep(lo - w, lo + w, edge);
		float detail = clamp(1.5 - w * 2.0, 0.0, 1.0);  // 0 where a cell is under a pixel or two
		float mean = groove_share * (2.0 - groove_share);  // area share of the grooves
		shade = mix(mean, groove, detail) * groove_dark * up_face;
	}
	ALBEDO = COLOR.rgb * (1.0 - shade) * (1.0 + grain);
	ROUGHNESS = rough;
	SPECULAR = spec;
}
