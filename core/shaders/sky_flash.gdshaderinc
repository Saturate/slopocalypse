// Lightning in the cloud, as seen from anywhere: the cloud layer draws it and puddles mirror
// it. The weather module sets it; zero without one.

// Where it struck (x, z), how high the cloud is, and how bright the flash is now, 0 to 1.
global uniform vec4 sky_flash;

const vec3 SKY_FLASH_COLOUR = vec3(0.55, 0.68, 1.0);
// How far from the strike the cloud glows, in metres.
const float SKY_FLASH_REACH = 520.0;

// How near the strike the cloud is that a look `way` from `from` ends on, 0 to 1.
float sky_flash_near(vec3 from, vec3 way) {
	return exp(-distance(from.xz + way.xz / max(way.y, 0.001) * sky_flash.z, sky_flash.xy) / SKY_FLASH_REACH);
}

vec3 sky_flash_light(float near) {
	return SKY_FLASH_COLOUR * sky_flash.w * (near + 0.04);
}
