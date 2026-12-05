// Colours written here are linear (saturated on purpose); uniforms are sRGB.
// Stylised sky: gradient, sun and sunset glow, sunlit cloud layer, stars.
// Driven by scripts/weather.gd. Sunrise and sunset get a warm band around the
// sun, a pink wash across the sky and clouds lit orange and pink from below.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.22, 0.48, 0.85);
uniform vec3 horizon_color : source_color = vec3(0.68, 0.84, 0.95);
uniform vec3 sun_color : source_color = vec3(1.0, 0.97, 0.9);
uniform vec3 sun_dir = vec3(0.0, 0.7, 0.7);    // towards the sun
uniform vec3 moon_dir = vec3(0.0, -0.7, 0.7);  // towards the moon
uniform float cover = 0.4;        // 0 clear .. 1 full cloud deck
uniform float overcast = 0.0;     // greys and flattens the clouds
uniform float darkness = 0.0;     // storm darkness
uniform float star_alpha = 0.0;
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
	float sh = sun_dir.y;
	float sd = dot(d, normalize(sun_dir));

	// How much "golden hour / twilight" there is: peaks with the sun at the horizon.
	float tw = smoothstep(0.35, 0.02, sh) * smoothstep(-0.28, -0.03, sh);
	float day = smoothstep(-0.2, 0.15, sh);

	// Base gradient
	vec3 col = mix(horizon_color, zenith_color, pow(hp, 0.45));

	// Sunset: a hot band around the sun on the horizon, a wide pink and violet
	// wash, and a faint pink "belt of Venus" opposite the sun.
	float side = sd * 0.5 + 0.5;
	float band = exp(-hp * 7.0);
	vec3 hot = vec3(1.0, 0.2, 0.03);
	vec3 pink = vec3(0.8, 0.12, 0.22);
	vec3 violet = vec3(0.16, 0.06, 0.3);
	col += hot * tw * band * pow(max(sd, 0.0), 3.0) * 1.6;
	col = mix(col, pink, tw * band * pow(side, 2.0) * 0.55);
	col = mix(col, violet, tw * exp(-hp * 2.0) * (1.0 - side) * 0.35);
	col *= 1.0 - overcast * 0.25 * tw;

	// Sun disc and halo (hidden by cloud and overcast)
	float sun_vis = smoothstep(-0.03, 0.01, h) * (1.0 - overcast * 0.9);
	float disc = smoothstep(0.99955, 0.9997, sd);
	float halo = pow(max(sd, 0.0), 300.0) * 1.5 + pow(max(sd, 0.0), 24.0) * 0.25;
	vec3 sun_add = sun_color * (disc * 18.0 + halo) * sun_vis;

	// Moon disc
	float md = dot(d, normalize(moon_dir));
	float moon = smoothstep(0.9993, 0.9995, md) * smoothstep(0.0, 0.05, h) * (1.0 - day);

	// Stars, only well above the horizon
	if (!AT_CUBEMAP_PASS && star_alpha > 0.001) {
		vec2 sp = vec2(atan(d.x, d.z) * 180.0, h * 360.0);
		float s = hash(floor(sp));
		float star = smoothstep(0.996, 1.0, s) * smoothstep(0.05, 0.25, h);
		col += vec3(0.9, 0.92, 1.0) * star * star_alpha * 1.5;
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
			vec2 to_sun = normalize(sun_dir.xz + vec2(0.0001)) * 0.12;
			float n2 = fbm(uv + to_sun);
			lit = clamp(0.55 + (n - n2) * 5.0, 0.0, 1.0);
		}
	}
	c = max(c, overcast * 0.85 * smoothstep(-0.05, 0.1, h));

	// Cloud colours: white by day; orange, salmon and pink at sunset with
	// violet shadows; dark blue grey at night; darker in storms.
	vec3 cl_lit = mix(vec3(1.0), mix(vec3(1.4, 0.42, 0.08), vec3(1.1, 0.25, 0.32), 1.0 - side), tw);
	cl_lit *= mix(0.06, 1.0, day) * (1.0 + pow(max(sd, 0.0), 6.0) * (0.6 + tw));
	vec3 cl_dark = mix(horizon_color * 0.75, vec3(0.14, 0.06, 0.18), tw * 0.8);
	cl_dark *= mix(0.15, 1.0, day);
	vec3 cloud = mix(cl_dark, cl_lit, lit);
	vec3 grey = vec3(dot(horizon_color, vec3(0.3, 0.55, 0.15))) * vec3(0.95, 0.97, 1.02);
	cloud = mix(cloud, grey, overcast * 0.75);
	cloud *= 1.0 - darkness * 0.65;

	col = mix(col, cloud, c);
	col += sun_add * (1.0 - c * 0.9);
	col += vec3(0.85, 0.87, 0.9) * moon * (1.0 - c);
	col = mix(col, vec3(0.8, 0.82, 0.95), flash * 0.6);
	COLOR = col;
}
