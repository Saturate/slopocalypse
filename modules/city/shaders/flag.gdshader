shader_type spatial;
render_mode cull_disabled;
// A long flag hung from a wall by its top edge: it sways out from the wall, more toward its
// foot and in a storm, and carries one of three plain marks so factions differ by more than colour.

global uniform float storm_wind;
uniform vec3 dye : source_color = vec3(0.6, 0.4, 0.2);
uniform int mark = 0;
uniform vec2 size = vec2(1.0, 2.7);

const float SWAY = 0.09;
const vec3 PALE = vec3(0.78, 0.75, 0.68);

void vertex() {
	float down = UV.y;
	float gust = 1.0 + 2.0 * storm_wind;
	float t = TIME * 1.4 + MODEL_MATRIX[3].x * 0.7;
	VERTEX.z -= down * SWAY * gust * (1.0 + 0.6 * sin(t - down * 4.0) + 0.3 * sin(t * 2.3 + UV.x * 3.0));
}

float marked(vec2 at) {
	if (mark == 0) {
		return step(abs(at.y), 0.1) + step(abs(at.y - 0.3), 0.05);
	}
	if (mark == 1) {
		float rise = at.y - abs(at.x) * 0.8;
		return step(abs(rise), 0.09) + step(abs(rise - 0.3), 0.09);
	}
	float r = length(at);
	return step(r, 0.3) * step(0.17, r);
}

void fragment() {
	vec2 at = (UV - vec2(0.5, 0.3)) * size;
	float hem = step(abs(UV.x - 0.5), 0.46);
	float weave = 0.95 + 0.05 * sin(UV.y * size.y * 90.0) * sin(UV.x * size.x * 90.0);
	ALBEDO = mix(dye, PALE, clamp(marked(at), 0.0, 1.0) * hem) * weave * mix(1.0, 0.78, UV.y);
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
}
