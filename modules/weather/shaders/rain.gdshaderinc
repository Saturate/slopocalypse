// Shared by the drops and their splashes: every vertex works out where its drop is from its
// own random numbers, so nothing is moved on the processor however hard it rains.

#include "res://core/shaders/wet_ground.gdshaderinc"

uniform vec3 box = vec3(26.0, 16.0, 26.0);

// The highest solid thing over a place, or far below when unknown or out of the map.
float roof_at(vec2 at) {
	vec2 off = abs(at - roof_area.xy);
	if (roof_area.w < 0.5 || max(off.x, off.y) > roof_area.z * 0.5 - ROOF_EDGE) {
		return -1.0e6;
	}
	return textureLod(roof_heights, at / roof_area.z, 0.0).r;
}

// `at` moved by whole boxes to where it is nearest `eye`: drops stay put in the world as the
// camera moves through them.
vec3 round_eye(vec3 at, vec3 eye) {
	vec3 low = eye - box * 0.5;
	return low + mod(at - low, box);
}
