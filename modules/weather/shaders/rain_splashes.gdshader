shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;
// Drops hitting whatever is highest under the sky, drawn as a few square bits flying apart.

#include "res://modules/weather/shaders/rain.gdshaderinc"

uniform float per_second = 2.4;
// The part of its turn a splash is seen for.
uniform float seen_for = 0.45;
uniform vec2 size = vec2(0.2, 0.12);
uniform float strength = 0.45;

const vec2 BITS = vec2(9.0, 5.0);

varying float into;
varying float fade;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	vec3 eye = CAMERA_POSITION_WORLD;
	float turn = TIME * per_second + CUSTOM0.z;
	float nth = floor(turn);
	into = fract(turn) / seen_for;
	vec2 spot = vec2(hash(CUSTOM0.xy + nth * 0.137), hash(CUSTOM0.yx + nth * 0.319)) * box.xz;
	vec3 at = round_eye(vec3(spot.x, eye.y, spot.y), eye);
	at.y = roof_at(at.xz) + 0.01;
	float away = distance(at, eye);
	bool lands = CUSTOM0.w < rain_amount && into < 1.0 && at.y > eye.y - box.y;
	vec3 across = normalize(cross(vec3(0.0, 1.0, 0.0), at - eye));
	at += across * (UV.x - 0.5) * size.x + vec3(0.0, UV.y * size.y, 0.0);
	fade = (1.0 - into) * (1.0 - smoothstep(box.x * 0.3, box.x * 0.5, away));
	VERTEX = lands ? (VIEW_MATRIX * vec4(at, 1.0)).xyz : vec3(0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 bit = floor(UV * BITS);
	float out_by = floor(into * 5.0);
	float up_by = floor(4.0 * into * (1.0 - into) * BITS.y * 0.99);
	bool side = abs(bit.x - 4.0) == min(out_by, 4.0) && bit.y == up_by;
	bool middle = bit.x == 4.0 && bit.y == floor(up_by * 0.6);
	if (!side && !middle) {
		discard;
	}
	ALBEDO = vec3(0.8, 0.86, 0.94);
	ALPHA = strength * fade;
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (LIGHT_IS_DIRECTIONAL ? 0.35 : 1.4);
}
