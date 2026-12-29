shader_type spatial;
// A flying pigeon: its wings beat by bending everything out from its body, each bird at its own
// moment. INSTANCE_CUSTOM: x = where in the beat it is (0 to 1), y = how hard it beats (0 glides).

const float BODY = 0.055;
const float BEATS = 7.0;

void vertex() {
	float out_from_body = max(0.0, abs(VERTEX.x) - BODY);
	float beat = sin((TIME * BEATS + INSTANCE_CUSTOM.x) * TAU);
	VERTEX.y += out_from_body * beat * mix(0.12, 1.05, INSTANCE_CUSTOM.y);
	VERTEX.y += beat * -0.012 * INSTANCE_CUSTOM.y;
}

void fragment() {
	// Colours are picked in sRGB.
	ALBEDO = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	ROUGHNESS = 0.92;
}
