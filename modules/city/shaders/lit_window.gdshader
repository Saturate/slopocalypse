shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, depth_draw_never;
// Lit windows: one pane per window facing out, so from inside there is nothing to see.
// COLOR is the lamp's tone, its alpha 1 for a window with bars; UV runs across and down the pane; UV2 holds when the light goes
// on and off, in hours since noon so an evening past midnight is one stretch.

uniform float since_noon = 0.0;
uniform float energy = 1.5;
// Someone may stand behind a window, so up close the glow lets them be seen.
uniform float near_alpha = 0.35;
uniform float far_alpha = 0.95;
uniform float near_distance = 20.0;
uniform float far_distance = 80.0;
// The mullion and transom as VoxApartment builds them, as shares of the pane.
uniform vec2 bar_half = vec2(0.0625, 0.054);
uniform float transom = 0.32;

varying float seen_from;

void vertex() {
	seen_from = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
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
	ALPHA = mix(near_alpha, far_alpha, smoothstep(near_distance, far_distance, seen_from));
}
