shader_type spatial;
// Voxel walls with the surface of what they are made of. Each vertex carries its voxel's
// material in alpha (1 - index / 255); the pattern is worked out from the place on the wall,
// so it costs no triangles, keeps its grid across voxels and shows on every face a hole
// opens. It fades to its own average as it gets too small to see, so walls don't shimmer.

uniform float detail : hint_range(0.0, 1.0) = 1.0;
uniform int brick = -1;
uniform int concrete = -1;
uniform int reinforced_concrete = -1;
uniform int cladding = -1;
uniform int plaster = -1;
uniform int lath = -1;
uniform int roof_tile = -1;
uniform int wood = -1;

varying vec3 at;
varying vec3 facing;
varying flat int made_of;

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Blocks `size` laid in rows, each row shifted `shift` of a block. Gives (height of the face
// above its joints 0 to 1, a number of its own per block, along the row in the block).
vec3 laid(vec2 p, vec2 size, float shift, float joint, float soft) {
	float row = floor(p.y / size.y);
	float x = p.x / size.x + row * shift;
	vec2 cell = vec2(floor(x), row);
	vec2 in_cell = vec2(fract(x), fract(p.y / size.y)) * size;
	vec2 edge = min(in_cell, size - in_cell);
	float up = smoothstep(joint * 0.5, joint * 0.5 + soft, min(edge.x, edge.y));
	return vec3(up, hash(cell + 17.0), in_cell.x / size.x);
}

// Height in metres, brightness and roughness of the surface at `p` metres along the face.
vec3 surface(vec2 p, int m, bool level) {
	if (m == brick) {
		vec3 b = laid(p, vec2(0.3, 0.075), 0.5, 0.011, 0.004);
		float grain = noise(p * 160.0);
		float face = 0.86 + 0.26 * b.y + 0.1 * (grain - 0.5);
		return vec3(b.x * 0.006 + grain * 0.0006, mix(1.12 + 0.1 * (grain - 0.5), face, b.x), 0.95 - 0.1 * b.x);
	}
	if (m == concrete || m == reinforced_concrete) {
		float broad = noise(p * 1.3);
		float fine = noise(p * 90.0);
		float pit = smoothstep(0.86, 0.95, noise(p * 34.0));
		return vec3(-pit * 0.003 + fine * 0.0005, 0.9 + 0.16 * broad + 0.06 * (fine - 0.5) - 0.22 * pit, 0.88);
	}
	if (m == plaster || m == lath || m == cladding) {
		float trowel = noise(p * vec2(7.0, 11.0));
		float fine = noise(p * 130.0);
		return vec3(trowel * 0.002 + fine * 0.0006, 0.95 + 0.08 * noise(p * 0.9) + 0.03 * (fine - 0.5), 0.93);
	}
	if (m == roof_tile) {
		vec3 t = laid(p, vec2(0.225, 0.3), 0.0, 0.006, 0.01);
		float roll = sin(t.z * PI);
		return vec3(roll * 0.03 * t.x, (0.72 + 0.3 * roll) * (0.9 + 0.2 * t.y), 0.75);
	}
	if (m == wood && level) {
		vec3 b = laid(p, vec2(1.8, 0.14), 0.37, 0.004, 0.003);
		float grain = noise(p * vec2(5.0, 120.0) + b.y * 40.0);
		return vec3(b.x * 0.002 + grain * 0.0003, (0.84 + 0.22 * b.y + 0.16 * (grain - 0.5)) * mix(0.55, 1.0, b.x), 0.5 + 0.15 * grain);
	}
	return vec3(0.0, 1.0, 0.92);
}

void vertex() {
	at = VERTEX;
	facing = NORMAL;
	made_of = int(round((1.0 - COLOR.a) * 255.0));
}

void fragment() {
	vec3 n = normalize(facing);
	vec3 a = abs(n);
	// Along the face: u level where the face stands up, v up it.
	vec3 u_axis = a.x > 0.5 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	vec3 v_axis = a.y > 0.5 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
	vec2 p = vec2(dot(at, u_axis), dot(at, v_axis));
	vec3 s = surface(p, made_of, a.y > 0.5);
	vec2 wide = fwidth(p);
	float pixel = max(wide.x, wide.y);
	float smallest = made_of == brick ? 0.075 : (made_of == roof_tile ? 0.225 : 0.14);
	float seen = detail * (1.0 - smoothstep(0.2, 0.6, pixel / smallest));
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * mix(1.0, s.y * s.y, seen);
	ROUGHNESS = mix(0.92, s.z, seen);
	float step_by = max(pixel, 0.0015);
	float du = surface(p + vec2(step_by, 0.0), made_of, a.y > 0.5).x - s.x;
	float dv = surface(p + vec2(0.0, step_by), made_of, a.y > 0.5).x - s.x;
	vec3 bent = normalize(n - (u_axis * du + v_axis * dv) / step_by * seen);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(bent, 0.0)).xyz);
}
