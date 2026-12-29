shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back;
// Window glass: clear straight on, a mirror for the sky along the street. What it reflects is
// drawn at full strength however clear the pane is, which plain see-through blending would fade.

uniform float clear : hint_range(0.0, 1.0) = 0.26;
uniform float along : hint_range(0.0, 1.0) = 0.85;
// Old panes are not quite flat, and no two hang the same: how far reflections wander.
uniform float wave = 0.035;

varying vec3 place;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 dice(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx) - 0.5;
}

void fragment() {
	vec3 own = COLOR.rgb;
	own = mix(pow((own + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), own * (1.0 / 12.92), lessThan(own, vec3(0.04045)));
	vec3 pane = dice(floor(place / vec3(1.5, 1.4, 1.5)));
	vec3 bend = wave * (pane + 0.35 * sin(place.yzx * 5.0 + pane * 6.0));
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(bend, 0.0)).xyz);
	float slant = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float see = mix(clear, along, slant * slant * slant);
	ALBEDO = own * see;
	ALPHA = see;
	METALLIC = 0.0;
	SPECULAR = 0.9;
	ROUGHNESS = 0.06;
}
