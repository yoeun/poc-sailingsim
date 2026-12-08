// Ticket 23: dashed docking ring, gate line and path drawn on a thin ribbon that follows the
// water (WaterRibbon). UV.x runs along the ribbon in dash periods (a dash every 1.0), UV.y across
// it (0..1); vertex COLOR.a hides parts over land. duty 1.0 draws a solid line.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform vec4 color : source_color = vec4(0.886, 0.702, 0.235, 1.0);
uniform float alpha : hint_range(0.0, 1.0) = 1.0;
uniform float duty : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	if (fract(UV.x) > duty) {
		discard;
	}
	float edge = smoothstep(0.0, 0.18, UV.y) * smoothstep(1.0, 0.82, UV.y);
	ALBEDO = color.rgb;
	ALPHA = color.a * alpha * COLOR.a * edge;
}
