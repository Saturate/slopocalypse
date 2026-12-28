shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled, specular_disabled;
// Falling rain. UV is the corner of a drop's quad, CUSTOM0 its random numbers.

#include "res://modules/weather/shaders/rain.gdshaderinc"

uniform vec3 fall = vec3(1.6, -11.0, 0.7);
uniform vec3 fallen = vec3(0.0);
uniform float drop_length = 0.42;
uniform float drop_width = 0.011;
// How far away a drop is a pixel wide: farther ones are drawn no thinner, only fainter.
uniform float thinnest = 0.0011;
uniform float strength = 0.34;

varying float seen;

void vertex() {
	vec3 eye = CAMERA_POSITION_WORLD;
	float pace = mix(0.85, 1.15, CUSTOM0.w);
	vec3 going = fall * pace;
	vec3 at = round_eye(CUSTOM0.xyz * box + fallen * pace, eye);
	float away = distance(at, eye);
	bool falls = CUSTOM0.w < rain_amount && at.y > roof_at(at.xz) && away > 1.0;
	vec3 along = normalize(going);
	vec3 across = normalize(cross(along, at - eye));
	float width = max(drop_width, away * thinnest);
	at += across * (UV.x - 0.5) * width - along * UV.y * drop_length;
	seen = drop_width / width * smoothstep(1.0, 3.5, away) * (1.0 - smoothstep(box.x * 0.35, box.x * 0.5, away));
	VERTEX = falls ? (VIEW_MATRIX * vec4(at, 1.0)).xyz : vec3(0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	ALBEDO = vec3(0.78, 0.84, 0.92);
	ALPHA = strength * seen * sin(UV.y * PI);
}

void light() {
	// Water lights up from any side.
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (LIGHT_IS_DIRECTIONAL ? 0.35 : 1.4);
}
