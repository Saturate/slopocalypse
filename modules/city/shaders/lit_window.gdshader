shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, depth_draw_never;
// Lit windows: one pane per window facing out, so from inside there is nothing to see.
// COLOR is the lamp's tone, its alpha 1 for a window with bars; UV runs across and down the pane; UV2 holds when the light goes
// on and off, in hours since noon so an evening past midnight is one stretch. CUSTOM0 is the
// middle of the pane's bottom edge.
// Someone behind a lit window must not be hidden by it: they can see out, so whoever looks in
// sees them as a dark shape against the glow.

uniform float since_noon = 0.0;
uniform float energy = 1.5;
// How solid the glow is, and how solid it stays over someone standing behind it.
uniform float solid = 0.92;
uniform float over_people = 0.12;
// Where people stand, from the pane's bottom edge in metres: how far in (past the window's
// own reveal), and between which heights (under the ceiling, above the floor).
uniform vec2 people_depth = vec2(0.45, 2.4);
uniform vec2 people_height = vec2(-0.7, 1.15);
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
// The mullion and transom as VoxApartment builds them, as shares of the pane.
uniform vec2 bar_half = vec2(0.0625, 0.054);
uniform float transom = 0.32;

varying flat vec3 pane_at;
varying flat vec3 pane_out;
varying flat vec3 pane_up;

void vertex() {
	pane_at = (MODELVIEW_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	pane_out = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, sign(CUSTOM0.z), 0.0)).xyz);
	pane_up = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	if (since_noon < UV2.x || since_noon >= UV2.y) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (COLOR.a > 0.5 && (abs(UV.x - 0.5) < bar_half.x || abs(UV.y - transom) < bar_half.y)) {
		discard;
	}
	// Brightest near the ceiling lamp, with a curtain's shade down each side.
	float curtain = smoothstep(0.0, 0.22, min(UV.x, 1.0 - UV.x));
	float light = mix(1.0, 0.55, UV.y) * mix(0.45, 1.0, curtain);
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * energy * light;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth_tex, SCREEN_UV, 0.0).r, 1.0);
	vec3 from_pane = behind.xyz / behind.w - pane_at;
	float inward = -dot(from_pane, pane_out);
	float height = dot(from_pane, pane_up);
	bool person = inward > people_depth.x && inward < people_depth.y && height > people_height.x && height < people_height.y;
	ALPHA = person ? over_people : solid;
}
