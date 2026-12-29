shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
// A tree's leaves: pictures of a few on cards (LeafSheets), lit as if the crown were round, with
// the sun coming through. Vertex alpha 0 is the dark inside of a clump, which has no picture.

#include "tree_common.gdshaderinc"

uniform sampler2DArray sheets : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float flutter = 0.035;
uniform float light_through = 0.6;

varying vec3 tint;
varying flat float sheet;
varying flat float solid;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	share = share_at(root, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	sheet = UV2.y;
	solid = 1.0 - COLOR.a;
	tint = pow(COLOR.rgb, vec3(2.2));
	if (is_gone(share)) {
		VERTEX = root;
	} else {
		VERTEX += swayed(VERTEX, root, UV2.x, TIME);
		// Each card shivers on its own.
		float t = TIME * (3.1 + 4.0 * storm_wind) + dot(VERTEX, vec3(1.7, 2.3, 1.1));
		VERTEX += NORMAL * sin(t) * flutter * (1.0 + 2.0 * storm_wind) * (1.0 - solid);
	}
}

void fragment() {
	// Read before anything is thrown away: which size of picture fits comes from the neighbours.
	vec2 leaf = texture(sheets, vec3(UV, sheet)).ra;
	float coarse = textureQueryLod(sheets, UV).x;
	if (is_hidden(share, FRAGCOORD.xy)) {
		discard;
	}
	float light = 0.7;
	if (solid < 0.5) {
		// Far off the holes between leaves average in and the crown would thin out.
		if (leaf.y * (1.0 + max(coarse, 0.0) * 0.2) < 0.5) {
			discard;
		}
		light = leaf.x;
	}
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = tint * mix(0.45, 1.25, light) * (1.0 - 0.22 * wetness);
	ROUGHNESS = mix(0.82, 0.5, wetness);
	SPECULAR = 0.25;
	BACKLIGHT = tint * vec3(1.15, 1.2, 0.6) * light_through * light * (1.0 - solid);
}
