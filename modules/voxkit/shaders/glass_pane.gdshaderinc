// A window pane, whether the room behind it is drawn (glass.gdshader) or not
// (far_glass.gdshader): what it mirrors, and how much of it is glass rather than what is behind.

uniform float clear : hint_range(0.0, 1.0) = 0.26;
uniform float along : hint_range(0.0, 1.0) = 0.85;
// Old panes are not quite flat, and no two hang the same: how far reflections wander.
uniform float wave = 0.035;

// What a pane too far off to see a room through shows of it.
uniform vec3 room : source_color = vec3(0.3, 0.29, 0.27);

varying vec3 place;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 dice(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx) - 0.5;
}

vec3 glass_colour(vec3 picked) {
	return mix(pow((picked + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), picked * (1.0 / 12.92), lessThan(picked, vec3(0.04045)));
}

// Which way the pane at `place` leans, in world space.
vec3 pane_bend(vec3 at) {
	vec3 pane = dice(floor(at / vec3(1.5, 1.4, 1.5)));
	return wave * (pane + 0.35 * sin(at.yzx * 5.0 + pane * 6.0));
}

float glass_share(float facing) {
	float slant = 1.0 - clamp(facing, 0.0, 1.0);
	return mix(clear, along, slant * slant * slant);
}
