shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
// A blast's fire: cubes thrown out from one point, white hot, then yellow, orange and dark
// red as they cool, and gone. CUSTOM0 is a cube's random numbers, UV2.x is 1 for an ember.

uniform float age = 0.0;
uniform float radius = 3.0;
uniform float seconds = 0.7;
uniform float ember_seconds = 1.8;
uniform float brightness = 6.0;
uniform float cube = 0.16;
// 1 while the player looks through a thermal sight: ThermalView.MARK, its colour for hot.
uniform float thermal = 0.0;

const vec3 HOT = vec3(1.0, 0.72, 0.28);
const vec3 WARM = vec3(1.0, 0.27, 0.025);
const vec3 COOL = vec3(0.32, 0.05, 0.02);

varying flat vec3 glow;

void vertex() {
	bool ember = UV2.x > 0.5;
	float turn = CUSTOM0.x * TAU;
	float up = ember ? mix(0.25, 1.0, CUSTOM0.y) : mix(-0.15, 1.0, CUSTOM0.y);
	vec3 way = vec3(cos(turn) * sqrt(1.0 - up * up), up, sin(turn) * sqrt(1.0 - up * up));
	float life = (ember ? ember_seconds : seconds) * mix(0.55, 1.0, CUSTOM0.z);
	float t = clamp(age / life, 0.0, 1.0);
	vec3 at;
	float size;
	if (ember) {
		at = way * radius * mix(1.4, 3.4, CUSTOM0.w) * age + vec3(0.0, -4.9 * age * age, 0.0);
		size = radius * 0.05 * (1.0 - t * t);
	} else {
		// Fast out of the ground, then hanging and rolling upward.
		float out_by = 1.0 - 0.6 * pow(1.0 - t, 4.0);
		at = way * radius * mix(0.1, 1.05, sqrt(CUSTOM0.w)) * out_by + vec3(0.0, radius * 0.45 * t * t, 0.0);
		size = radius * cube * mix(0.6, 1.5, CUSTOM0.z) * mix(0.7, 1.0, smoothstep(0.0, 0.15, t)) * (1.0 - pow(t, 3.0));
	}
	// The middle stays hot longest; embers glow on nearly to the end.
	float heat = ember ? 0.75 - 0.5 * t : clamp(1.08 - t * mix(1.0, 2.1, CUSTOM0.w) - CUSTOM0.w * 0.12, 0.0, 1.0);
	// A cube burns away as it cools, so none is left hanging dark in the air.
	size *= ember ? 1.0 : smoothstep(0.02, 0.4, heat);
	glow = mix(mix(COOL, WARM, smoothstep(0.0, 0.45, heat)), HOT, smoothstep(0.55, 1.0, heat)) * brightness * mix(0.04, 1.0, heat * heat);
	VERTEX = at + VERTEX * (t < 1.0 ? size : 0.0);
}

void fragment() {
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face = (INV_VIEW_MATRIX * vec4(face * sign(dot(face, -VERTEX)), 0.0)).xyz;
	// Sides and undersides glow less than tops, or neighbouring cubes melt into one patch.
	ALBEDO = mix(glow * (0.72 + 0.28 * face.y + 0.12 * abs(face.x)), vec3(1.0, 0.0, 1.0), thermal);
}
