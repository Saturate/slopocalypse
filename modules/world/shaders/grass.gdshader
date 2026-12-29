shader_type spatial;
render_mode world_vertex_coords, cull_disabled;
// Grass, planted from a map of the ground (GrassMap): each clump reads how high the ground
// is where it stands, how tall, dry and thick the grass there is, and grows to match.
// Gusts cross the field as waves; the taller the grass, the further it leans.

uniform sampler2DArray maps : filter_linear, repeat_disable;
instance uniform int layer = 0;
// GrassMap.CELL and SIDE.
const float CELL = 16.0;
const float SIDE = 33.0;

uniform float near = 14.0;
uniform float reach = 56.0;
uniform float far_share = 0.12;
// Share of the planting drawn at all (the player's "Thick grass" setting).
uniform float planted = 1.0;
uniform float short_grass = 0.12;
uniform float tall_grass = 0.7;
// Half a blade's width, metres.
uniform float blade = 0.016;
uniform vec3 green = vec3(0.1, 0.2, 0.04);
uniform vec3 straw = vec3(0.45, 0.33, 0.11);
uniform vec3 char = vec3(0.018, 0.014, 0.01);
uniform vec2 wind = vec2(0.85, 0.53);
uniform float gust_metres = 17.0;
uniform float gust_speed = 4.5;

global uniform float storm_wind;

// GrassPress: its texture, its low corner on the ground, its clock and its blasts.
uniform sampler2D press : filter_nearest, repeat_enable;
uniform vec2 press_corner = vec2(1e9);
uniform float press_now = 0.0;
uniform vec4 blasts[4];
uniform int blast_count = 0;
uniform float blast_seconds = 6.0;
const float PRESS_SIDE = 256.0;
const float PRESS_STEP = 0.25;
const float HELD = 0.35;
// Metres a second a blast's push travels.
const float BLAST_SPEED = 45.0;

varying vec3 colour;
varying float shade;

// GrassField.share_at, of what is planted.
float thickness(float away) {
	return planted * mix(1.0, far_share, smoothstep(near, reach * 0.5, away));
}

float gust_at(vec2 at) {
	float along = dot(at, wind) - TIME * gust_speed;
	float across = dot(at, vec2(-wind.y, wind.x));
	float wave = sin(along / gust_metres * 6.283 + sin(across * 0.13) * 1.6);
	float ripple = sin(along * 1.1 + across * 0.7) * 0.5 + 0.5;
	return smoothstep(-0.3, 1.0, wave) * 0.75 + ripple * 0.25;
}

// Which way the grass at `at` is pressed, as long as it is hard: 1 lies flat.
vec2 pressed_at(vec2 at) {
	vec2 out_way = vec2(0.0);
	vec2 inside = at - press_corner;
	if (min(inside.x, inside.y) > 1.0 && max(inside.x, inside.y) < PRESS_SIDE * PRESS_STEP - 1.0) {
		vec4 texel = textureLod(press, (at / PRESS_STEP + 0.5) / PRESS_SIDE, 0.0);
		out_way = texel.rg * (1.0 - smoothstep(HELD, 1.0, (press_now - texel.b) / max(texel.a, 0.01)));
	}
	for (int i = 0; i < blast_count; i++) {
		vec2 from = at - blasts[i].xy;
		float far = length(from);
		if (far < blasts[i].z) {
			float age = press_now - blasts[i].w;
			float hard = (1.0 - far / blasts[i].z) * smoothstep(0.0, 1.5, age * BLAST_SPEED - far) * (1.0 - smoothstep(HELD, 1.0, age / blast_seconds));
			out_way += from / max(far, 0.01) * min(hard * 1.6, 1.0);
		}
	}
	return out_way / max(length(out_way), 1.0);
}

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec2 inside = root.xz / CELL - floor(root.xz / CELL);
	vec4 map = textureLod(maps, vec3((inside * (SIDE - 1.0) + 0.5) / SIDE, float(layer)), 0.0);
	float away = distance(root.xz, CAMERA_POSITION_WORLD.xz);
	float share = thickness(away);
	float room = map.a * share - INSTANCE_CUSTOM.x;
	float stands = map.g;
	if (room <= 0.0 || stands < 0.03 || away > reach) {
		VERTEX = root;
	} else {
		float tall = smoothstep(short_grass, tall_grass, stands);
		float grown = smoothstep(0.0, 0.12 * share, room) * (1.0 - smoothstep(reach * 0.75, reach, away));
		float up = VERTEX.y - root.y;
		mat2 turn = mat2(normalize(MODEL_MATRIX[0].xz), normalize(MODEL_MATRIX[2].xz));
		vec2 side = VERTEX.xz - root.xz;
		// Fewer clumps further out, so each is wider and the ground stays as covered.
		float wide = blade * min(inversesqrt(share), 3.0) * mix(0.9, 1.25, tall);
		float high = stands * UV.y * mix(0.7, 1.2, INSTANCE_CUSTOM.y) * grown;
		vec2 out_way = turn * vec2(cos(UV.x), sin(UV.x));
		float bend = up * up;
		float gust = gust_at(root.xz);
		vec2 lean = out_way * (0.28 + 0.2 * INSTANCE_CUSTOM.z);
		lean += wind * gust * mix(0.12, 0.42, tall);
		lean += vec2(sin(TIME * 3.1 + root.x * 2.0 + UV.x), cos(TIME * 2.7 + root.z * 2.0)) * 0.05;
		lean += (wind * (0.5 + 0.4 * gust) + vec2(sin(TIME * 9.0 + root.x), cos(TIME * 8.0 + root.z)) * 0.08) * storm_wind;
		vec2 pressed = pressed_at(root.xz);
		float flat_down = length(pressed);
		lean *= 1.0 - flat_down * 0.8;
		float leaning = min(length(lean), 1.1);
		lean *= leaning / max(length(lean), 0.0001) * bend * high;
		VERTEX.xz = root.xz + turn * UV2 * inversesqrt(share) + side * wide + lean + pressed * high * up * 0.85;
		VERTEX.y = root.y + map.r + up * high * (1.0 - 0.35 * leaning * leaning * bend) * (1.0 - 0.88 * flat_down);
		// Seeded tips turn to straw first, and tall grass seeds.
		float burnt = clamp(map.b - 1.0, 0.0, 1.0);
		float dry = clamp(min(map.b, 1.0) * 0.85 + (INSTANCE_CUSTOM.w - 0.5) * 0.3, 0.0, 1.0);
		float seeded = tall * smoothstep(0.6, 1.0, up) * step(0.45, INSTANCE_CUSTOM.w) * 0.55;
		colour = mix(green, straw * 0.8, max(dry, seeded)) * mix(0.7, 1.15, INSTANCE_CUSTOM.z);
		// Singed blade by blade: straw further out, black at the rim.
		colour = mix(colour, char, smoothstep(0.15, 0.75, burnt + (INSTANCE_CUSTOM.w - 0.5) * 0.4));
		// Down among the blades it is dark, darker the deeper; a gust turns their light side up.
		shade = mix(mix(0.6, 0.2, tall), 1.05, up) * (1.0 + gust * tall * up * 0.3);
		// Lying down it shows its sides to the sky.
		shade = mix(shade, 0.85, flat_down * 0.7);
	}
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// Lit as the ground is: a blade's own facing would turn half of them black.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALBEDO = colour * shade;
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
}
