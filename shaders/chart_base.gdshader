// Chart base layer (ticket 20): depth bands, land, coastline, contours and coral / rock crosses,
// rendered once per region load by ChartBaseBaker onto a full-screen quad in a SubViewport.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

// The region depth image as R16: r * 655.35 - 10 = charted depth below LAT (ticket 54 datum).
uniform sampler2D depth_tex : filter_linear, repeat_disable;
// Bottom code per pixel (code / 255), nearest.
uniform sampler2D code_tex : filter_nearest, repeat_disable;
uniform vec2 grid_size = vec2(1600.0);  // depth / bottom image pixels
uniform vec2 atlas_px = vec2(2000.0);
uniform float datum_m = 0.0;  // LAT below MSL
uniform float sand_max_m = 2.0;
uniform float grid_px = 12.0;
uniform vec4 band0 : source_color;
uniform vec4 band1 : source_color;
uniform vec4 band2 : source_color;
uniform vec4 band3 : source_color;
uniform vec4 band4 : source_color;
uniform vec4 sand_color : source_color;
uniform vec4 veg_color : source_color;
uniform vec4 coast_color : source_color;
uniform vec4 contour_color : source_color;
uniform vec4 hazard_color : source_color;

float depth_at(vec2 uv) {
	return texture(depth_tex, uv).r * 655.35 - 10.0;
}

int band_of(float d) {
	if (d < 2.0) return 0;
	if (d < 5.0) return 1;
	if (d < 10.0) return 2;
	if (d < 20.0) return 3;
	return 4;
}

float is_land(ivec2 p) {
	ivec2 q = clamp(p, ivec2(0), ivec2(grid_size) - 1);
	return texelFetch(code_tex, q, 0).r < 0.5 / 255.0 ? 1.0 : 0.0;
}

// Land (bottom code 0) as 0..1, bilinear between pixel centres: a smooth coastline.
float land_at(vec2 uv) {
	vec2 p = uv * grid_size - 0.5;
	ivec2 i = ivec2(floor(p));
	vec2 f = fract(p);
	float a = mix(is_land(i), is_land(i + ivec2(1, 0)), f.x);
	float b = mix(is_land(i + ivec2(0, 1)), is_land(i + ivec2(1, 1)), f.x);
	return mix(a, b, f.y);
}

void fragment() {
	vec2 uv = UV;
	vec2 px = uv * atlas_px;
	float d = depth_at(uv);
	bool land = land_at(uv) >= 0.5;
	vec3 col;
	if (land) {
		col = (-d - datum_m < sand_max_m) ? sand_color.rgb : veg_color.rgb;
	} else {
		int b = band_of(d);
		col = b == 0 ? band0.rgb : b == 1 ? band1.rgb : b == 2 ? band2.rgb : b == 3 ? band3.rgb : band4.rgb;
		// Contours: the band index differs across this texel (half a texel either way).
		vec2 h = 0.5 / atlas_px;
		int bl = band_of(depth_at(uv - vec2(h.x, 0.0)));
		int br = band_of(depth_at(uv + vec2(h.x, 0.0)));
		int bu = band_of(depth_at(uv - vec2(0.0, h.y)));
		int bd = band_of(depth_at(uv + vec2(0.0, h.y)));
		if (bl != br || bu != bd) {
			col = mix(col, contour_color.rgb, contour_color.a);
		}
		// Coral and rock: a "+" centred on each grid cell whose centre is coral or rock.
		vec2 c = floor(px / grid_px) * grid_px + grid_px * 0.5;
		int code = int(round(texture(code_tex, c / atlas_px).r * 255.0));
		if (code == 3 || code == 4) {
			vec2 l = abs(px - c);
			if ((l.x < 3.0 && l.y < 0.6) || (l.y < 3.0 && l.x < 0.6)) {
				col = hazard_color.rgb;
			}
		}
	}
	// Coastline: land meets water within 0.75 texel.
	vec2 k = 0.75 / atlas_px;
	bool a = land_at(uv - vec2(k.x, 0.0)) >= 0.5;
	bool b2 = land_at(uv + vec2(k.x, 0.0)) >= 0.5;
	bool u = land_at(uv - vec2(0.0, k.y)) >= 0.5;
	bool w = land_at(uv + vec2(0.0, k.y)) >= 0.5;
	if (a != b2 || u != w) {
		col = coast_color.rgb;
	}
	COLOR = vec4(col, 1.0);
}
