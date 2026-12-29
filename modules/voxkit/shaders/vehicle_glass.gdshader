shader_type spatial;
render_mode cull_disabled, depth_draw_never;
// A vehicle's windows: see-through, brighter towards a glancing look, dusty in the corners.

uniform vec4 tint : source_color = vec4(0.12, 0.16, 0.16, 0.2);
uniform float wear : hint_range(0.0, 1.0) = 0.5;
uniform float seed = 0.0;

const vec3 DUST = vec3(0.4, 0.35, 0.27);

varying vec3 at;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	vec4 low = vec4(hash(i), hash(i + vec3(1.0, 0.0, 0.0)), hash(i + vec3(0.0, 1.0, 0.0)), hash(i + vec3(1.0, 1.0, 0.0)));
	vec4 high = vec4(hash(i + vec3(0.0, 0.0, 1.0)), hash(i + vec3(1.0, 0.0, 1.0)), hash(i + vec3(0.0, 1.0, 1.0)), hash(i + vec3(1.0)));
	vec4 mid = mix(low, high, f.z);
	return mix(mix(mid.x, mid.y, f.x), mix(mid.z, mid.w, f.x), f.y);
}

void vertex() {
	at = CUSTOM0.xyz;
}

void fragment() {
	float glancing = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 3.0);
	vec3 p = at + seed * 3.7;
	float dirt = wear * smoothstep(0.35, 1.0, noise(p * 2.3) * 0.6 + noise(p.zxy * 6.1 + p.yzx * 2.7) * 0.3 + noise(p * 170.0) * 0.12 + 0.05) * 0.3;
	ALBEDO = mix(tint.rgb, DUST, clamp(dirt * 2.0, 0.0, 1.0));
	ALPHA = clamp(tint.a + glancing * 0.5 + dirt, 0.0, 0.92);
	ROUGHNESS = 0.05 + dirt;
	SPECULAR = 0.7;
}
