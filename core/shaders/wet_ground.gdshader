shader_type spatial;
// Voxel roads and pavements: vertex colours, as VoxGenerator.material() draws them, that get
// wet.
// StandardMaterial3D asks for Burley; a shader that names no diffuse mode gets Lambert.
render_mode diffuse_burley;

#include "res://core/shaders/wet_ground.gdshaderinc"

uniform float dry_roughness : hint_range(0.0, 1.0) = 0.92;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	// Colours are picked in sRGB.
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 albedo = COLOR.rgb;
	float roughness = dry_roughness;
	float specular = 0.5;
	vec3 surface;
	float puddle = wet_ground(world_pos, world_normal, 1.0, true, albedo, roughness, specular, surface);
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	SPECULAR = specular;
	if (puddle > 0.5) {
		NORMAL = normalize((VIEW_MATRIX * vec4(surface, 0.0)).xyz);
		EMISSION = puddle_flash(world_pos, surface, CAMERA_POSITION_WORLD);
	}
}
