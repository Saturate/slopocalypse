shader_type spatial;
// wet_ground.gdshader for ground drawn in two steps, detailed near by and simpler further off,
// that cross over a few pixels at a time. Apart from it, so ground without steps never pays for
// dropping pixels.
render_mode diffuse_burley;

#define STEPS
#include "res://core/shaders/wet_ground.gdshaderinc"

uniform float dry_roughness : hint_range(0.0, 1.0) = 0.92;

#include "res://core/shaders/wet_ground_surface.gdshaderinc"
