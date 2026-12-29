shader_type spatial;
// Drawn before anything else see-through, with depth: lit windows stand in front of it.
render_mode depth_draw_always, cull_disabled;
// StencilMarks.PERSON: someone at a window can see out and shoot, so they must show. Only
// see-through materials can read the mark, which is why this one writes ALPHA.
stencil_mode read, compare_not_equal, 1;
// The windows of a house so far off that its rooms are not drawn: glass.gdshader's panes over
// a room's own dim colour, so nothing lights up when the rooms come in.

#include "res://modules/voxkit/shaders/glass_pane.gdshaderinc"

void fragment() {
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(pane_bend(place), 0.0)).xyz);
	float see = glass_share(dot(NORMAL, VIEW));
	ALBEDO = glass_colour(COLOR.rgb) * see + room * (1.0 - see);
	ALPHA = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.9;
	ROUGHNESS = 0.06;
}
