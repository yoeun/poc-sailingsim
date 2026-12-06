// Stylised sky (ticket 15), ported from the proof of concept. Colours written here are linear
// (saturated on purpose); uniforms marked source_color are sRGB. Gradient, sunset glow, sun
// disc, phased moon, stars and a sunlit cloud deck. Driven by world/sky/sky_controller.gd.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.18, 0.43, 0.82);
uniform vec3 horizon_color : source_color = vec3(0.66, 0.84, 0.95);
uniform vec3 sun_color : source_color = vec3(1.0, 0.97, 0.9);
uniform vec3 sun_dir = vec3(0.0, 0.7, 0.7);    // towards the sun
uniform vec3 moon_dir = vec3(0.0, -0.7, 0.7);  // towards the moon
uniform float moon_phase = 0.5;   // 0 new, 0.25 first quarter, 0.5 full
uniform float moon_light = 0.0;   // 0..1 moonlight on the clouds and sky (phase, height, cloud)
uniform float cover = 0.4;        // 0 clear .. 1 full cloud deck
uniform float overcast = 0.0;     // greys and flattens the clouds
uniform float darkness = 0.0;     // storm darkness
uniform float star_alpha = 0.0;   // 0 by day .. 1 in the dark of night, x (1 - cover)
uniform float flash = 0.0;        // lightning
uniform vec2 cloud_offset = vec2(0.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = rot * p * 2.03 + vec2(17.0, 9.0);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	float hp = max(h, 0.0);
	vec3 sdir = normalize(sun_dir);
	float sh = sdir.y;
	float sd = dot(d, sdir);

	// How much "golden hour / twilight" there is: peaks with the sun at the horizon.
	float tw = smoothstep(0.35, 0.02, sh) * smoothstep(-0.28, -0.03, sh);
	float day = smoothstep(-0.2, 0.15, sh);

	// Base gradient
	vec3 col = mix(horizon_color, zenith_color, pow(hp, 0.45));

	// Sunset: a hot band around the sun on the horizon, a wide pink and violet
	// wash, and a faint pink "belt of Venus" opposite the sun. Weaker under cloud.
	float clear = 1.0 - overcast * 0.8;
	float side = sd * 0.5 + 0.5;
	float band = exp(-hp * 7.0);
	vec3 hot = vec3(1.0, 0.2, 0.03);
	vec3 pink = vec3(0.8, 0.12, 0.22);
	vec3 violet = vec3(0.16, 0.06, 0.3);
	col += hot * tw * band * pow(max(sd, 0.0), 3.0) * 1.6 * clear;
	col = mix(col, pink, tw * band * pow(side, 2.0) * 0.55 * clear);
	col = mix(col, violet, tw * exp(-hp * 2.0) * (1.0 - side) * 0.35 * clear);
	col *= 1.0 - overcast * 0.25 * tw;

	// Sun disc and halo (hidden by cloud and overcast)
	float sun_vis = smoothstep(-0.03, 0.01, h) * (1.0 - overcast * 0.9) * (1.0 - smoothstep(0.8, 0.92, cover));
	float disc = smoothstep(0.999877, 0.999945, sd);  // 0.6 deg radius, 0.3 deg soft edge
	float halo = pow(max(sd, 0.0), 300.0) * 1.5 + pow(max(sd, 0.0), 24.0) * 0.25;
	vec3 sun_add = sun_color * (disc * 18.0 + halo) * sun_vis;

	// Moon: a stylised, larger disc shaded by its phase (the lit side faces the sun)
	vec3 mdir = normalize(moon_dir);
	float md = dot(d, mdir);
	vec3 moon_col = vec3(0.0);
	float moon_a = 0.0;
	if (md > 0.9990) {
		vec3 tp = d / md - mdir;
		vec3 right = normalize(sdir - mdir * dot(sdir, mdir) + vec3(0.00001, 0.0, 0.0));
		vec3 up = cross(mdir, right);
		float rad = 0.0345;
		vec2 q = vec2(dot(tp, right), dot(tp, up)) / rad;
		float r2 = dot(q, q);
		if (r2 < 1.0) {
			float a = moon_phase * 6.2831853;
			vec3 nrm = vec3(q, sqrt(1.0 - r2));
			vec3 ld = vec3(abs(sin(a)), 0.0, -cos(a));
			float lit = smoothstep(-0.03, 0.05, dot(nrm, ld));
			float mare = 0.82 + 0.18 * noise(q * 5.0 + 3.0);
			moon_col = vec3(0.92, 0.93, 0.96) * mare * (0.06 + 0.94 * lit);
			moon_a = smoothstep(1.0, 0.94, r2) * smoothstep(-0.02, 0.05, h) * (1.0 - day);
		}
	}

	// Stars: points on a fine direction grid, only well above the horizon
	if (!AT_CUBEMAP_PASS && star_alpha > 0.001 && h > 0.0) {
		vec2 sp = vec2(atan(d.x, d.z) * 520.0, asin(clamp(h, -1.0, 1.0)) * 520.0);
		vec2 cell = floor(sp);
		float s = hash(cell);
		if (s > 0.9975) {
			vec2 c = fract(sp) - vec2(0.3 + 0.4 * hash(cell + 7.1), 0.3 + 0.4 * hash(cell + 3.7));
			float star = smoothstep(0.55, 0.0, length(c));
			float mag = 0.35 + 0.65 * hash(cell + 11.3);
			float wide = (s > 0.9993) ? 1.8 : 1.0;
			col += vec3(0.9, 0.93, 1.0) * star * mag * wide * star_alpha * smoothstep(0.02, 0.2, h) * 2.0;
		}
	}

	// Cloud layer: a flat deck seen in perspective, thinning to the horizon.
	float c = 0.0;
	float lit = 0.5;
	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.12) * 1.6 + cloud_offset;
		float n = fbm(uv);
		float lo = mix(0.62, 0.18, cover);
		c = smoothstep(lo, lo + 0.22, n) * smoothstep(0.0, 0.12, h);
		if (!AT_CUBEMAP_PASS) {
			// Bright where the cloud thins towards the sun: cheap self shadowing.
			vec2 to_sun = normalize(sdir.xz + vec2(0.0001)) * 0.12;
			float n2 = fbm(uv + to_sun);
			lit = clamp(0.55 + (n - n2) * 5.0, 0.0, 1.0);
		}
	}
	c = max(c, overcast * 0.85 * smoothstep(-0.05, 0.1, h));

	// Cloud colours: white by day; orange, salmon and pink at sunset with
	// violet shadows; dark blue grey at night (lifted by moonlight); darker in storms.
	vec3 cl_lit = mix(vec3(1.0), mix(vec3(1.4, 0.42, 0.08), vec3(1.1, 0.25, 0.32), 1.0 - side), tw);
	cl_lit *= mix(0.06, 1.0, day) * (1.0 + pow(max(sd, 0.0), 6.0) * (0.6 + tw));
	cl_lit += vec3(0.30, 0.36, 0.55) * moon_light * (1.0 - day) * 0.9;
	vec3 cl_dark = mix(horizon_color * 0.75, vec3(0.14, 0.06, 0.18), tw * 0.8);
	cl_dark *= mix(0.15, 1.0, day);
	vec3 cloud = mix(cl_dark, cl_lit, lit);
	vec3 grey = vec3(dot(horizon_color, vec3(0.3, 0.55, 0.15))) * vec3(0.95, 0.97, 1.02);
	cloud = mix(cloud, grey, overcast * 0.75);
	cloud *= 1.0 - darkness * 0.65;

	col = mix(col, cloud, c);
	col += sun_add * (1.0 - c * 0.9);
	col = mix(col, moon_col * 1.2, moon_a * (1.0 - c * 0.95));
	col = mix(col, vec3(0.8, 0.82, 0.95), flash * 0.6);
	if (!AT_CUBEMAP_PASS) {
		// A static dither under one 8-bit step hides banding in the slow gradient.
		col += (hash(FRAGCOORD.xy) - 0.5) * (1.6 / 255.0) * (0.3 + col);
	}
	COLOR = col;
}
