// Wet ground (docs/decisions/0026): ground open to the sky gets darker and shinier with the
// world's `wetness`, and puddles spread over its flat tops. The weather module sets the
// globals; without it they stay as project.godot has them, which is dry.

#include "res://core/shaders/sky_flash.gdshaderinc"

global uniform float wetness;
// How hard it rains, 0 to 1: rings in the puddles.
global uniform float rain_amount;
// The height of the highest solid thing over each cell round the camera, wrapped round.
global uniform sampler2D roof_heights : filter_nearest, repeat_enable;
// The middle of the ground the heights cover (x, z), its side in metres, and 1 once known.
global uniform vec4 roof_area;
global uniform sampler2D puddle_shapes : filter_nearest_mipmap, repeat_enable;

// One texel a decimetre, so puddle edges step like the road's own voxels.
const float PUDDLE_SPAN = 51.2;
// Kerbs, steps, hoods and the uphill side of a slope, this far above the ground, don't
// shelter it.
const float ROOF_CLEARANCE = 1.8;
// A side face reads the cover just outside itself.
const float ROOF_OUTSET = 0.1;
// The outermost metre of cover counts as unknown: the camera moves on between uploads.
const float ROOF_EDGE = 1.0;
// Shelter ends in a ragged line, up to half this many metres either way, not a ruled one. It
// steps like the voxels, FRAY_CELLS to the metre.
const float ROOF_FRAY = 1.6;
const float FRAY_SPAN = 12.8;
const float FRAY_CELLS = 10.0;
// The noise value puddles start from as the ground begins to get wet, and when soaked.
const float PUDDLE_FIRST = 0.9;
const float PUDDLE_SOAKED = 0.58;
// Wetness at which the whole surface is damp; more only grows the puddles.
const float DAMP_BY = 0.5;
// Puddles mirror more than water does looked at from above, or near ones go black.
const float PUDDLE_SPECULAR = 1.0;
// The least of a lightning flash a puddle mirrors, looked at from right above.
const float PUDDLE_FLASH = 0.3;

// Puddle rings: one drop at a time in each cell this wide, this many a second in hard rain.
const float RING_CELL = 0.45;
const float RINGS_A_SECOND = 1.7;
const float RING_WIDTH = 0.035;
const float RING_TILT = 0.35;

vec2 ring_random(vec2 cell) {
	return fract(sin(vec2(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)))) * 43758.5453);
}

// How a puddle's surface leans at `at` from the rings spreading in it.
vec2 ring_lean(vec2 at) {
	vec2 cell = floor(at / RING_CELL);
	float turn = TIME * RINGS_A_SECOND + ring_random(cell).x * 7.0;
	vec2 drop = ring_random(cell + floor(turn) * 0.71);
	// Harder rain has more of its cells hit.
	if (drop.x * 0.98 + 0.01 > rain_amount) {
		return vec2(0.0);
	}
	float age = fract(turn);
	vec2 from = at - (cell + 0.3 + ring_random(cell + floor(turn) * 0.37) * 0.4) * RING_CELL;
	float off = length(from) - age * RING_CELL * 0.45;
	float ring = smoothstep(RING_WIDTH, 0.0, abs(off)) * sign(off) * (1.0 - age);
	return normalize(from + 0.0001) * ring * RING_TILT;
}

float open_to_sky(vec3 at, vec3 facing) {
	vec2 spot = (floor((at.xz + facing.xz * ROOF_OUTSET) * FRAY_CELLS) + 0.5) / FRAY_CELLS;
	spot += (vec2(textureLod(puddle_shapes, spot / FRAY_SPAN, 0.0).r, textureLod(puddle_shapes, spot.yx / FRAY_SPAN, 0.0).r) - 0.5) * ROOF_FRAY;
	vec2 off = abs(spot - roof_area.xy);
	if (roof_area.w < 0.5 || max(off.x, off.y) > roof_area.z * 0.5 - ROOF_EDGE) {
		return 1.0;
	}
	return step(textureLod(roof_heights, spot / roof_area.z, 0.0).r, at.y + ROOF_CLEARANCE);
}

// Wets a surface at `at` facing `facing` (both in world space). `soak`: how much darker and
// shinier it gets, 0 to 1. `pools`: whether puddles form on it. Returns 1 in a puddle, which
// faces `surface`: level whatever it lies on, but for the rings of falling rain.
float wet_ground(vec3 at, vec3 facing, float soak, bool pools, inout vec3 albedo, inout float roughness, inout float specular, out vec3 surface) {
	surface = vec3(0.0, 1.0, 0.0);
	if (wetness <= 0.0) {
		return 0.0;
	}
	float shape = texture(puddle_shapes, at.xz / PUDDLE_SPAN).r;
	float damp = open_to_sky(at, facing) * smoothstep(0.0, DAMP_BY, wetness);
	float puddle = pools && facing.y > 0.9 && damp > 0.0 ? step(mix(PUDDLE_FIRST, PUDDLE_SOAKED, wetness), shape) : 0.0;
	damp *= soak;
	albedo *= mix(mix(1.0, 0.62, damp), 0.45, puddle);
	roughness = mix(mix(roughness, 0.32, damp), 0.05, puddle);
	specular = mix(specular, PUDDLE_SPECULAR, puddle);
	if (puddle > 0.5 && rain_amount > 0.0) {
		vec2 lean = ring_lean(at.xz) + ring_lean(at.zx + 17.3).yx;
		surface = normalize(vec3(lean.x, 1.0, lean.y));
	}
	return puddle;
}

// What a puddle at `at` facing `surface` mirrors of lightning in the cloud, seen from `eye`.
vec3 puddle_flash(vec3 at, vec3 surface, vec3 eye) {
	if (sky_flash.w <= 0.0) {
		return vec3(0.0);
	}
	vec3 look = normalize(at - eye);
	vec3 way = reflect(look, surface);
	float mirrored = mix(PUDDLE_FLASH, 1.0, pow(1.0 - clamp(-dot(look, surface), 0.0, 1.0), 5.0));
	return sky_flash_light(sky_flash_near(at, way)) * mirrored;
}
