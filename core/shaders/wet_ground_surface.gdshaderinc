// How roads and pavements are drawn, once `dry_roughness` and wet_ground.gdshaderinc are in.

varying vec3 world_pos;
varying vec3 world_normal;
#ifdef STEPS
// Metres from the camera by which the detailed one has given way to the simpler one, and over
// how many. Every spot of the ground changes at its own distance, so a road does it bit by bit.
uniform float step_until = 0.0;
uniform float step_change = 0.0;
uniform bool step_far = false;
varying flat vec3 eye;
#endif

void vertex() {
	// Colours are picked in sRGB.
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
#ifdef STEPS
	// The player's own camera, in the shadow passes too.
	eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
#endif
}

void fragment() {
#ifdef STEPS
	float near_shown = 1.0 - smoothstep(step_until - step_change, step_until, distance(world_pos, eye));
	// Interleaved gradient noise: even, and never the same in two neighbouring pixels.
	float grain = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
	if ((grain < near_shown) == step_far) {
		discard;
	}
#endif
	vec3 albedo = COLOR.rgb;
	float roughness = dry_roughness;
	float specular = 0.5;
	vec3 surface;
	float puddle = wet_ground(world_pos, world_normal, 1.0, true, albedo, roughness, specular, surface);
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	SPECULAR = specular;
	if (puddle > 0.5) {
		NORMAL = normalize((VIEW_MATRIX * vec4(surface, 0.0)).xyz);
		EMISSION = puddle_flash(world_pos, surface, CAMERA_POSITION_WORLD);
	}
}
