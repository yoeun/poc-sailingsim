// One navigation lamp (ticket 30): the emissive lens (sprite = false, the lamp's own small mesh)
// or its camera-facing glow sprite (sprite = true, a unit quad). Both show only while the camera
// is inside the lamp's horizontal arc, with a soft edge of soft_deg just outside it. The arc is
// measured in the lamp's own frame (the boat's: forward -Z, starboard +X), so heel and pitch do
// not change it. The sprite keeps at least min_px pixels on screen at any distance and fades out
// between fade_start_m and fade_end_m (a small boat's lights are visible to 2 nm).
// Ticket 62: the lamp writes its own fog. The engine's fog would add the fog colour over the
// whole additive sprite (a grey square in daylight fog), so the light is dimmed by the fog's
// transmittance instead (global light_fog_density, Weather sets it from the Environment's
// density x Weather.LIGHT_FOG_SHARE: ticket 95, a lamp outshines the haze that greys land). In
// Learn's thick fog (global light_fog_fade_m > 0, FogOverlay) it is drawn as normal inside
// light_fog_fade_m and fades out by 1.5 x that, without the transmittance.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform vec3 lamp_color : source_color = vec3(1.0);
uniform float energy = 1.5;
uniform float arc_center_deg = 0.0; // relative bearing of the arc's centre: 0 ahead, + starboard
uniform float arc_half_deg = 180.0;
uniform float soft_deg = 2.0;
uniform float soft_start_deg = 1.0; // the cut-off starts this far outside the arc
uniform bool sprite = false;
uniform float glow_m = 0.4; // sprite diameter up close
uniform float min_px = 3.0; // bright core never smaller than this on screen
uniform float core_frac = 0.7; // core diameter / sprite diameter
uniform float toward_cam_m = 0.6; // the sprite is drawn this far toward the camera (no clipping)
uniform float fade_start_m = 3704.0;
uniform float fade_end_m = 5556.0;
const float REF_HEIGHT_PX = 800.0; // project.godot window/size/viewport_height
global uniform float light_fog_density;
global uniform float light_fog_fade_m;

varying float v_vis;
varying vec2 v_uv;

void vertex() {
	vec3 to_cam = CAMERA_POSITION_WORLD - NODE_POSITION_WORLD;
	mat3 basis = mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz),
			normalize(MODEL_MATRIX[2].xyz));
	vec3 local = transpose(basis) * to_cam;
	float rel = degrees(atan(local.x, -local.z));
	float off = abs(mod(rel - arc_center_deg + 540.0, 360.0) - 180.0);
	// Full inside the arc, cut off over soft_deg just outside it (COLREGs Annex I: 1-3 deg).
	float edge = arc_half_deg + soft_start_deg;
	float vis = 1.0 - smoothstep(edge, edge + soft_deg, off);
	if (arc_half_deg >= 180.0) {
		vis = 1.0;
	}
	float dist = length(to_cam);
	v_uv = VERTEX.xy * 2.0;
	if (sprite) {
		vec3 center = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		// Ticket 95: PROJECTION_MATRIX[1][1] is negative here (the projection flips y), so without
		// abs() px_m was negative and min_px never applied: every lamp shrank to glow_m, a speck
		// at a few hundred metres. min_px counts pixels of the game's 800 px tall base resolution,
		// so a lamp keeps its share of the screen on a Retina or 4K display and at any render
		// scale.
		float px_m = 2.0 * dist / (abs(PROJECTION_MATRIX[1][1]) * REF_HEIGHT_PX);
		float diam = max(glow_m, min_px * px_m / core_frac);
		center += normalize(-center) * min(toward_cam_m, dist * 0.5);
		VERTEX = center + vec3(VERTEX.xy * diam, 0.0);
		vis *= 1.0 - smoothstep(fade_start_m, fade_end_m, dist);
	} else {
		VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}
	if (light_fog_fade_m > 0.0) {
		vis *= 1.0 - smoothstep(light_fog_fade_m, light_fog_fade_m * 1.5, dist);
	} else {
		vis *= exp(-max(light_fog_density, 0.0) * dist);
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
	v_vis = vis;
}

void fragment() {
	float a = v_vis;
	if (sprite) {
		float r = length(v_uv);
		float core = 1.0 - smoothstep(core_frac * 0.6, core_frac, r);
		float halo = pow(max(1.0 - r, 0.0), 3.0) * 0.5;
		a *= max(core, halo);
	}
	ALBEDO = lamp_color * energy * a;
	FOG = vec4(0.0); // no fog colour added (see above)
}
