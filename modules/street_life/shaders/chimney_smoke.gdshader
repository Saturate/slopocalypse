shader_type spatial;
render_mode skip_vertex_transform, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Puffs over the chimneys, all worked out here: INSTANCE_CUSTOM.x is where in its life a puff
// starts, .y a number of its own. `wind` in m/s; a puff rises, drifts, swells and thins out.

uniform vec2 wind = vec2(1.6, 0.7);
uniform float seconds = 7.0;
uniform float seen = 170.0;

varying float age;
varying float own;
varying float near;

void vertex() {
	age = fract(TIME / seconds + INSTANCE_CUSTOM.x);
	own = INSTANCE_CUSTOM.y;
	float alive = age * seconds;
	vec3 base = MODEL_MATRIX[3].xyz;
	vec3 at = base + vec3(0.0, 0.9 * alive - 0.05 * alive * alive, 0.0);
	// Slower out of the lee of the roof than up in the wind.
	at.xz += wind * alive * smoothstep(0.0, 0.5, age) * 0.8;
	at += vec3(sin(own * 40.0 + alive), sin(own * 23.0 + alive * 0.7) * 0.4, cos(own * 31.0 + alive * 1.3)) * 0.35 * age;
	float across = mix(0.35, 2.4, sqrt(age)) * (0.8 + 0.4 * own);
	near = 1.0 - smoothstep(seen * 0.7, seen, distance(CAMERA_POSITION_WORLD, base));
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 world = at + (right * VERTEX.x + up * VERTEX.y) * across * step(0.001, near);
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

float puff(vec2 p) {
	float lumps = sin(p.x * 7.0 + own * 50.0) * sin(p.y * 6.0 + own * 90.0) * 0.12;
	return 1.0 - smoothstep(0.35, 1.0, length(p) + lumps);
}

void fragment() {
	ALBEDO = vec3(0.5, 0.5, 0.5);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA = puff(UV * 2.0 - 1.0) * smoothstep(0.0, 0.08, age) * pow(1.0 - age, 1.6) * 0.5 * near;
}
