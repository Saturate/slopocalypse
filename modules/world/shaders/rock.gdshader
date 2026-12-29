shader_type spatial;
// Rocks: vertex colours, as VoxGenerator.material() draws them, coming out of nothing a few
// pixels at a time before the edge of what is loaded.
// StandardMaterial3D's own distance fade measures from the shadow pass's camera, hundreds of
// metres from here, which took the shadows of rocks far off.
render_mode diffuse_burley;

// Metres from the camera.
uniform float whole_to = 220.0;
uniform float gone_by = 260.0;

varying float shown;

void vertex() {
	// Colours are picked in sRGB.
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	shown = 1.0 - smoothstep(whole_to, gone_by, distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz));
}

void fragment() {
	// Interleaved gradient noise: even, and never the same in two neighbouring pixels.
	if (fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) >= shown) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.92;
}
