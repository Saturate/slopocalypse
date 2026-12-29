shader_type spatial;
// Voxel roads and pavements: vertex colours, as VoxGenerator.material() draws them, that get
// wet.
// StandardMaterial3D asks for Burley; a shader that names no diffuse mode gets Lambert.
render_mode diffuse_burley;

#include "res://core/shaders/wet_ground.gdshaderinc"

uniform float dry_roughness : hint_range(0.0, 1.0) = 0.92;

#include "res://core/shaders/wet_ground_surface.gdshaderinc"
