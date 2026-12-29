shader_type spatial;
render_mode world_vertex_coords;
// A tree's bark, drawn round and up the trunk (UV: once round, metres up): ridges and cracks,
// or a birch's white skin with dark slits, and pale grain where the wood is broken open.
// Vertex alpha: 0 bare wood, 0.5 ridged, 1 birch.

#include "tree_common.gdshaderinc"

varying vec3 tint;
varying flat float style;
varying vec2 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Smooth noise that comes round again after `turns` cells across.
float noise(vec2 p, float turns) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, turns);
	float x1 = mod(i.x + 1.0, turns);
	return mix(mix(hash(vec2(x0, i.y)), hash(vec2(x1, i.y)), f.x), mix(hash(vec2(x0, i.y + 1.0)), hash(vec2(x1, i.y + 1.0)), f.x), f.y);
}

float ridges(vec2 p) {
	float bend = noise(vec2(p.x * 6.0, p.y * 1.6), 6.0) * 0.12;
	float wide = abs(noise(vec2((p.x + bend) * 22.0, p.y * 2.2), 22.0) - 0.5) * 2.0;
	float fine = noise(vec2(p.x * 48.0, p.y * 9.0), 48.0);
	return smoothstep(0.05, 0.6, wide) * 0.75 + fine * 0.25;
}

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	share = share_at(root, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	tint = pow(COLOR.rgb, vec3(2.2));
	style = COLOR.a;
	at = UV;
	if (is_gone(share)) {
		VERTEX = root;
	} else {
		VERTEX += swayed(VERTEX, root, UV2.x, TIME);
	}
}

void fragment() {
	if (is_hidden(share, FRAGCOORD.xy)) {
		discard;
	}
	vec3 colour = tint;
	if (style > 0.75) {
		// Slits run round the trunk, and the foot is black and cracked.
		float slit = smoothstep(0.7, 0.8, noise(vec2(at.x * 7.0, at.y * 13.0), 7.0)) * smoothstep(0.35, 0.6, noise(vec2(at.x * 3.0, at.y * 2.1 + 9.0), 3.0));
		float low = smoothstep(1.7, 0.1, at.y);
		float foot = smoothstep(0.86, 0.98, low * 0.62 + noise(vec2(at.x * 9.0, at.y * 7.0), 9.0) * 0.5 + noise(vec2(at.x * 26.0, at.y * 19.0), 26.0) * 0.16);
		colour = mix(colour * (0.9 + 0.16 * noise(vec2(at.x * 9.0, at.y * 24.0), 9.0)), vec3(0.03, 0.028, 0.025), max(slit, foot * 0.8));
	} else if (style > 0.25) {
		float here = ridges(at);
		colour *= mix(0.58, 1.2, here);
		// Moss low down on one side.
		float moss = smoothstep(1.5, 0.1, at.y) * smoothstep(0.45, 0.75, noise(vec2(at.x * 5.0, at.y * 3.0 + 4.0), 5.0));
		colour = mix(colour, vec3(0.07, 0.11, 0.03), moss * 0.55);
	} else {
		colour *= 0.82 + 0.3 * hash(floor(vec2(at.x * 40.0, at.y * 3.0)));
	}
	ALBEDO = colour * (1.0 - 0.35 * wetness);
	ROUGHNESS = mix(0.92, 0.6, wetness);
	SPECULAR = 0.3;
}
