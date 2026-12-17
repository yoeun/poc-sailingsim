// Floating ice (#18): bergy bits, growlers and brash, drawn as MultiMesh instances (IceVisuals).
// One mesh per kind and LOD holds a lathe of rings (IceMeshes); the variant of an instance
// reshapes it here, so six bergy variants share one MultiMesh. Mesh vertices carry UV = (segment,
// ring) ids, UV2.x = the ring's role (0 plain, 1 the waterline notch, 2 the top ring, 3 the step ring below it), COLOR =
// the face colour (white and blue above the water, blue-green below it); the mesh's y runs
// from -1 (the draft) to +1 (the freeboard) and its waterline radius is 1.
//
// Per instance (MultiMesh custom data): x = variant, y = freeboard / waterline radius, z = draft
// / waterline radius, w = opacity 0..1 (dithered, so the ice stays in the opaque pass). The
// instance transform carries the heading, the lean on the wave and the waterline radius.
shader_type spatial;

// Per variant: a = (top ring scale, radial jitter, waterline notch depth, blue tint),
// b = (stretch x, stretch z, lean x, lean z): the lean shifts the top by that many radii.
uniform vec4 shape_a[6];
uniform vec4 shape_b[6];
// c = (height jitter: above-water vertices sink by up to this share, step ring scale, step ring
// height shift, flare: the faces lean out (+) or in (-) with height).
uniform vec4 shape_c[6];
uniform float roughness_above = 0.4;
uniform float specular_above = 0.5;
uniform float glass = 0.0; // 0 = frosted bergy ice, 1 = glassy growler
uniform vec3 tint_blue = vec3(0.55, 0.76, 0.92);

varying float v_fade;
varying float v_depth; // how far the vertex lies below the waterline, in radii (>= 0)
varying float v_tint;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	int v = clamp(int(INSTANCE_CUSTOM.x + 0.5), 0, 5);
	vec4 a = shape_a[v];
	vec4 b = shape_b[v];
	vec4 c = shape_c[v];
	float role = UV2.x;
	float h = hash21(UV + vec2(float(v) * 3.17, float(v) * 1.31));
	vec2 xz = VERTEX.xz * (1.0 + a.y * (h * 2.0 - 1.0)) * b.xy;
	if (role > 2.5) {
		xz *= c.y;
	} else if (role > 1.5) {
		xz *= a.x;
	} else if (role > 0.5) {
		xz *= 1.0 - a.z;
	}
	float up = max(VERTEX.y, 0.0);
	xz *= 1.0 + c.w * up;
	xz += b.zw * up;
	float ay = VERTEX.y;
	if (ay > 0.0 && dot(VERTEX.xz, VERTEX.xz) > 1e-6) {
		// Uneven heights: the upper rings sink by a per-vertex share; the step ring also shifts.
		ay *= 1.0 - c.x * hash21(UV * 1.7 + vec2(float(v) * 5.1, 2.3));
		if (role > 2.5) {
			ay += c.z;
		}
	}
	float yy = ay > 0.0 ? ay * INSTANCE_CUSTOM.y : VERTEX.y * INSTANCE_CUSTOM.z;
	v_depth = max(-yy, 0.0);
	v_fade = INSTANCE_CUSTOM.w;
	v_tint = a.w;
	VERTEX = vec3(xz.x, yy, xz.y);
}

void fragment() {
	if (v_fade < 0.999) {
		float n = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (n >= v_fade) {
			discard;
		}
	}
	// Flat shaded (low poly): the face normal from screen-space derivatives.
	vec3 nrm = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(nrm, VIEW) < 0.0) {
		nrm = -nrm;
	}
	NORMAL = nrm;
	vec3 col = pow(COLOR.rgb, vec3(2.2)); // the mesh colours are sRGB
	float above = step(v_depth, 0.0001);
	col = mix(col, pow(tint_blue, vec3(2.2)), v_tint * above * 0.45);
	ALBEDO = col;
	ROUGHNESS = mix(roughness_above, 0.3, glass);
	SPECULAR = mix(specular_above, 0.55, glass);
}
