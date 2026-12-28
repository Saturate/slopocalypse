shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// The cloud layer: a flat ceiling of square cells, looked up where each line of sight meets
// it. Drawn on a dome as far away as depth goes, so no camera's reach cuts it off.

global uniform sampler2D puddle_shapes : repeat_enable, filter_linear_mipmap;

uniform float cloud = 0.0;
uniform float storm = 0.0;
uniform vec2 drift = vec2(0.0);
uniform vec3 sky : source_color = vec3(0.5);
uniform float height = 420.0;
uniform float cell = 20.0;
uniform vec2 struck = vec2(0.0);
uniform float flash = 0.0;

const float STEPS = 7.0;
const vec3 FLASH_COLOUR = vec3(0.55, 0.68, 1.0);

varying vec3 way;

void vertex() {
	way = VERTEX;
	vec4 at = PROJECTION_MATRIX * vec4(mat3(VIEW_MATRIX) * VERTEX, 1.0);
	// Depth runs from 1 near to 0 far: just in front of nothing at all.
	POSITION = vec4(at.xy, 1.0e-7 * at.w, at.w);
}

void fragment() {
	vec3 look = normalize(way);
	float up = max(look.y, 0.001);
	vec2 at = CAMERA_POSITION_WORLD.xz + look.xz / up * height;
	vec2 place = (floor((at + drift) / cell) + 0.5) * cell;
	float shape = textureLod(puddle_shapes, place / 2600.0, 0.0).r * 0.75 + textureLod(puddle_shapes, place / 710.0 + 0.37, 0.0).r * 0.25;
	// The noise keeps to its middle: spread out, then stepped like everything else here.
	shape = clamp((shape - 0.5) * 2.2 + 0.5, 0.0, 1.0);
	float shade = floor(shape * STEPS) / STEPS;
	float low = mix(0.72, 0.38, storm);
	vec3 colour = sky * mix(low, 1.12, shade);
	float cover = smoothstep(1.0 - cloud * 1.25, 1.12 - cloud * 1.25, shape + 0.12);
	// Cells far off are smaller than a pixel, and the lid ends in haze anyway.
	float haze = smoothstep(0.04, 0.24, look.y);
	float near = exp(-distance(at, struck) / 650.0);
	colour += FLASH_COLOUR * flash * (near * 0.85 + 0.05) * mix(0.35, 1.0, shade);
	ALBEDO = colour;
	ALPHA = cover * max(haze, min(1.0, flash * near) * smoothstep(0.0, 0.05, look.y)) * min(1.0, cloud * 1.5);
}
