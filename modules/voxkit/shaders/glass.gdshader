shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back;
// StencilMarks.PERSON: whoever is behind a pane shows through it, near and far.
stencil_mode read, compare_not_equal, 1;
// Window glass: clear straight on, a mirror for the sky along the street. What it reflects is
// drawn at full strength however clear the pane is, which plain see-through blending would fade.
// So is the haze, which makes clear panes glow white far off. A house with a stand-in for far
// off has panes that turn solid with distance, and by `solid_by` look just like the stand-in's
// (far_glass.gdshader), which then takes over.

#include "res://modules/voxkit/shaders/glass_pane.gdshaderinc"

// The middle of the house in its own space, which the change is measured to, and how many
// metres from the camera its panes start to turn solid and are. 0: they never do.
uniform vec3 house = vec3(0.0);
uniform float clear_to = 0.0;
uniform float solid_by = 0.0;

void fragment() {
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(pane_bend(place), 0.0)).xyz);
	float see = glass_share(dot(NORMAL, VIEW));
	float away = distance((MODEL_MATRIX * vec4(house, 1.0)).xyz, CAMERA_POSITION_WORLD);
	float solid = solid_by > 0.0 ? smoothstep(clear_to, solid_by, away) : 0.0;
	ALBEDO = glass_colour(COLOR.rgb) * see + room * (1.0 - see) * solid;
	ALPHA = mix(see, 1.0, solid);
	METALLIC = 0.0;
	SPECULAR = 0.9;
	ROUGHNESS = 0.06;
}
