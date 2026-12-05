// Sea floor (ticket 54, world/region/seabed_mesh.gd): flat shaded low-poly triangles, each
// coloured by the bottom type under its provoking vertex (sRGB vertex colours). The water
// above tints it: red fades first, then green, so sand reads turquoise a few metres down.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert;

uniform vec3 absorption = vec3(0.22, 0.06, 0.035); // per metre of water, linear colour

varying flat vec3 v_col;
varying float v_depth;

void vertex() {
	vec3 c = COLOR.rgb;
	v_col = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
	v_depth = max(-(MODEL_MATRIX * vec4(VERTEX, 1.0)).y, 0.0);
}

void fragment() {
	vec3 n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(n, VIEW) < 0.0) {
		n = -n;
	}
	NORMAL = n;
	ALBEDO = v_col * exp(-absorption * v_depth);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
