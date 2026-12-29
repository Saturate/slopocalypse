shader_type spatial;
render_mode cull_back, shadows_disabled, specular_disabled;
// A plume as cubes inside the sphere the server tracks: dark soot where the fire burns out,
// then rising, paling and shrinking away. INSTANCE_CUSTOM is a cube's place in a unit
// sphere and one random number. Solid, so a plume needs no sorting.

uniform vec3 smoke_colour : source_color = vec3(0.45, 0.44, 0.43);
uniform vec3 soot_colour : source_color = vec3(0.07, 0.06, 0.055);
uniform float soot_seconds = 3.5;
uniform float cube = 0.125;

instance uniform float age = 0.0;
instance uniform float radius = 1.0;
// How far the plume's middle has risen from where it started.
instance uniform float risen = 0.0;
// 1 while the smoke is at its thickest, 0 once it is gone.
instance uniform float share = 1.0;
// 1 with the naked eye, less through a thermal sight.
instance uniform float seen = 1.0;
instance uniform float turn = 0.0;

varying flat vec3 tone;

float hash(float n) {
	return fract(sin(n * 78.233) * 43758.5453);
}

void vertex() {
	float own = INSTANCE_CUSTOM.w;
	float other = hash(own);
	vec3 place = INSTANCE_CUSTOM.xyz;
	// Each layer turns at its own pace, so the plume rolls instead of spinning as one piece.
	float angle = turn + age * mix(0.05, 0.16, other);
	place.xz = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle))) * place.xz;
	vec3 at = place * radius;
	// What would be in the ground is folded up over it: a blast's smoke sits on the road.
	at.y = abs(at.y + risen) - risen;
	float appear = smoothstep(mix(0.05, 0.5, own), mix(0.4, 1.1, own), age);
	// They go one after another, each shrinking, rather than the whole plume at once.
	float left = smoothstep(other * 0.75, other * 0.75 + 0.25, share);
	float drawn = step(own, seen);
	// Finer towards the outside, so the edge frays.
	float grain = mix(1.35, 0.6, smoothstep(0.35, 1.0, length(place)));
	float size = radius * cube * mix(0.55, 1.4, other) * grain * appear * left * drawn;
	// Nothing right on the lens.
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	size *= smoothstep(0.4, 1.6, distance(eye, at));
	float pale = smoothstep(0.0, 1.0, (age + own * 1.5) / soot_seconds);
	float light_side = mix(0.62, 1.08, clamp(place.y * 0.5 + 0.5, 0.0, 1.0));
	tone = mix(soot_colour, smoke_colour, pale) * light_side * mix(0.86, 1.12, own);
	VERTEX = at + VERTEX * size;
}

void fragment() {
	ALBEDO = tone;
	ROUGHNESS = 1.0;
	// Light scatters through smoke, so its shaded side is never as dark as a stone's.
	BACKLIGHT = tone * 0.5;
}
