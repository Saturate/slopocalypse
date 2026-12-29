shader_type spatial;
// Everything solid on a vehicle, from one material: paint worn to primer and bare metal at the
// edges, rust, mud and dust, rubber, plastic, cloth, wood and lamps. Vertices carry the colour
// with the material in alpha (1 - index / 255), how close they are to an edge in UV.x, and
// their place on the whole vehicle in CUSTOM0, so patterns run on from part to part.

// How much of the paint is gone and how much dirt is on it.
uniform float wear : hint_range(0.0, 1.0) = 0.5;
uniform float seed = 0.0;
// How high up the vehicle mud reaches, and where it is thrown up: behind each axle.
uniform float mud_top = 0.8;
uniform float axle = 1.35;
// Wheels are caked round their rim instead of up to a height.
uniform bool wheel = false;
// How brightly its lamps glow, 0 when they are off.
uniform float lamps = 0.0;

const int PAINT = 0;
const int STEEL = 1;
const int DARK_METAL = 2;
const int RUBBER = 3;
const int PLASTIC = 4;
const int FABRIC = 5;
const int WOOD = 6;
const int MIRROR = 7;
const int LAMP = 8;

const vec3 RUST_DARK = vec3(0.09, 0.032, 0.014);
const vec3 RUST_LIGHT = vec3(0.3, 0.115, 0.04);
const vec3 PRIMER = vec3(0.2, 0.19, 0.18);
const vec3 BARE = vec3(0.3, 0.29, 0.275);
const vec3 MUD = vec3(0.16, 0.115, 0.07);
const vec3 DUST = vec3(0.36, 0.3, 0.22);

varying vec3 at;
varying vec3 facing;
varying flat int made_of;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	vec4 low = vec4(hash(i), hash(i + vec3(1.0, 0.0, 0.0)), hash(i + vec3(0.0, 1.0, 0.0)), hash(i + vec3(1.0, 1.0, 0.0)));
	vec4 high = vec4(hash(i + vec3(0.0, 0.0, 1.0)), hash(i + vec3(1.0, 0.0, 1.0)), hash(i + vec3(0.0, 1.0, 1.0)), hash(i + vec3(1.0)));
	vec4 mid = mix(low, high, f.z);
	return mix(mix(mid.x, mid.y, f.x), mix(mid.z, mid.w, f.x), f.y);
}

void vertex() {
	at = CUSTOM0.xyz;
	facing = NORMAL;
	made_of = int(round((1.0 - COLOR.a) * 255.0));
}

void fragment() {
	vec3 p = at + vec3(seed * 7.31, seed * 3.17, seed * 5.73);
	float edge = UV.x;
	// Small patterns fade out before they are finer than the picture.
	float pixel = length(fwidth(at));
	float fine_seen = 1.0 - smoothstep(0.004, 0.02, pixel);
	float broad = noise(p * 2.6);
	float middling = noise(p * 11.0);
	float small = noise(p * 38.0);
	float fine = mix(0.5, noise(p * 150.0), fine_seen);
	vec3 colour = pow(COLOR.rgb, vec3(2.2));
	float rough = 0.6;
	float metal = 0.0;
	float bump = 0.0;
	float bump_height = 0.0;
	float low = wheel ? 0.0 : 1.0 - smoothstep(0.45, 1.05, at.y);

	if (made_of == PAINT) {
		// Paint fades where the sun gets at it.
		float sunned = max(facing.y, 0.0);
		colour = mix(colour, colour * 1.12 + 0.02, sunned * wear) * (0.94 + 0.12 * broad);
		rough = 0.17 + 0.16 * wear * broad + 0.1 * sunned * wear;
		float gone = edge * (0.38 + 0.48 * wear) + (middling - 0.5) * 0.6 + (broad - 0.5) * 0.3 + (small - 0.5) * 0.5 + (fine - 0.5) * 0.18;
		float chipped = smoothstep(0.62, 0.66, gone) * step(0.01, wear);
		float primer = smoothstep(0.55, 0.58, gone) * step(0.01, wear);
		// Rust starts in blisters, mostly low down, and eats outwards.
		float eaten = broad * 0.62 + middling * 0.3 + small * 0.2 + fine * 0.06 + low * 0.16 + edge * 0.05;
		float limit = mix(1.08, 0.66, wear);
		float rust = smoothstep(limit, limit + 0.035, eaten);
		float stain = smoothstep(limit - 0.11, limit + 0.02, eaten) * 0.55 * wear;
		colour = mix(colour, colour * 0.45 + RUST_LIGHT * 0.35, stain);
		colour = mix(colour, PRIMER, primer * 0.8);
		vec3 shiny = mix(BARE, RUST_LIGHT, smoothstep(0.45, 0.75, middling + low * 0.3) * 0.75);
		colour = mix(colour, shiny, chipped);
		rough = mix(rough, 0.42, chipped);
		metal = chipped * 0.75;
		vec3 rusty = mix(RUST_DARK, RUST_LIGHT, small * 0.7 + fine * 0.5);
		colour = mix(colour, rusty, rust);
		rough = mix(rough, 0.95, rust);
		metal *= 1.0 - rust;
		// Sheet that is not quite flat any more, so what it reflects wavers.
		bump = (noise(p * vec3(3.1, 2.3, 3.7)) - 0.5) * 0.007 * wear - max(chipped, rust) * 0.0006 + rust * (small * 0.0012 + fine * 0.0006);
	} else if (made_of == STEEL || made_of == DARK_METAL) {
		bool dark = made_of == DARK_METAL;
		float gone = edge * (0.4 + 0.45 * wear) + (middling - 0.5) * 0.5 + (small - 0.5) * 0.5;
		float chipped = smoothstep(0.6, 0.68, gone) * step(0.01, wear);
		float eaten = broad * 0.5 + middling * 0.4 + small * 0.25 + fine * 0.08 + low * 0.1;
		float limit = mix(1.15, dark ? 0.76 : 0.82, wear);
		float rust = smoothstep(limit, limit + 0.08, eaten);
		metal = dark ? 0.0 : 0.65;
		rough = dark ? 0.48 + 0.12 * fine : 0.36 + 0.18 * middling;
		colour *= 0.9 + 0.2 * small;
		colour = mix(colour, BARE * 0.8, chipped);
		metal = mix(metal, 0.8, chipped);
		colour = mix(colour, mix(RUST_DARK, RUST_LIGHT, small), rust * 0.9);
		rough = mix(rough, 0.95, rust);
		metal *= 1.0 - rust;
		bump = rust * small * 0.001 + fine * 0.0002;
	} else if (made_of == RUBBER) {
		colour *= 0.85 + 0.3 * middling;
		rough = 0.82 + 0.1 * fine;
		// Dust sits in the grooves and on the sidewall; the road rubs the blocks clean.
		colour = mix(colour, DUST * 0.55, wear * (1.0 - edge) * (0.06 + 0.3 * middling * broad));
		bump = fine * 0.0002;
	} else if (made_of == PLASTIC) {
		colour *= 0.92 + 0.16 * small;
		rough = 0.62 + 0.12 * fine;
		bump = fine * 0.0003;
	} else if (made_of == FABRIC) {
		float weave = mix(0.5, noise(p * vec3(420.0, 420.0, 90.0)), fine_seen);
		colour *= 0.75 + 0.3 * broad + 0.25 * weave;
		rough = 0.95;
		bump = weave * 0.0004;
	} else if (made_of == WOOD) {
		float grain = noise(p * vec3(70.0, 70.0, 3.0));
		colour *= 0.6 + 0.5 * grain + 0.25 * middling;
		rough = 0.85;
		bump = grain * 0.0008;
	} else if (made_of == MIRROR) {
		rough = 0.18;
		metal = 1.0;
	} else if (made_of == LAMP) {
		rough = 0.1;
		// Ribs moulded in the lens.
		float ribs = abs(fract((at.x + at.y) * 45.0) - 0.5);
		colour *= mix(1.0, 0.75 + 0.6 * ribs, fine_seen);
		SPECULAR = 0.7;
		EMISSION = colour * lamps;
	}

	// Mud below the belt, thickest behind the wheels, broken up at its edge; dust on top.
	float reach;
	if (wheel) {
		reach = 0.24 + 0.2 * middling - edge * 0.5;
	} else {
		float behind = max(exp(-pow((at.z - axle + 0.62) / 0.3, 2.0)), exp(-pow((at.z + axle + 0.62) / 0.3, 2.0)));
		reach = (mud_top + behind * 0.3 - at.y) * 1.7;
	}
	float mud = smoothstep(0.4, 0.7, reach * (0.35 + wear) + (broad - 0.5) * 0.7 + (small - 0.5) * 0.6 + (fine - 0.5) * 0.2) * smoothstep(0.0, 0.3, wear);
	float dusty = wear * (0.1 + 0.22 * max(facing.y, 0.0) + 0.3 * clamp(reach, 0.0, 1.0)) * (0.5 + broad);
	if (made_of == RUBBER) {
		dusty *= 0.35;
	} else if (made_of == MIRROR || made_of == LAMP) {
		mud *= 0.25;
		dusty *= 0.35;
	}
	colour = mix(colour, DUST, clamp(dusty, 0.0, 0.55));
	rough = mix(rough, 0.95, clamp(dusty * 1.4, 0.0, 0.8));
	colour = mix(colour, MUD * (0.75 + 0.5 * small), mud * 0.92);
	rough = mix(rough, 0.97, mud);
	metal *= 1.0 - max(mud, dusty);
	bump += mud * (0.0008 + small * 0.0014);

	// The bump's slope from how it changes between pixels: no tangents needed on any shape.
	vec3 n = normalize(NORMAL);
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 r1 = cross(dy, n);
	vec3 r2 = cross(n, dx);
	float det = dot(dx, r1);
	vec3 slope = sign(det) * (dFdx(bump) * r1 + dFdy(bump) * r2);
	NORMAL = normalize(abs(det) * n - slope * (1.0 - smoothstep(0.006, 0.03, pixel)));

	ALBEDO = colour;
	ROUGHNESS = rough;
	METALLIC = metal;
}
