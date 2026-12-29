// What bark and leaves share: they sway together, and a tree far off gives way to a simpler one
// and then to nothing a few pixels at a time, so none is ever seen to change or appear.

global uniform float storm_wind;
global uniform float wetness;

// Metres from the camera: where the near tree gives way to the far one, and where that ends.
// Either at 0 is never.
uniform float detail = 0.0;
uniform float seen = 0.0;
// Half as long as the change takes, metres.
uniform float blend = 7.0;
uniform bool is_far = false;
uniform float sway = 1.0;
uniform vec2 wind = vec2(0.85, 0.53);

// x: how much of the near tree shows here, y: how much of any.
varying flat vec2 share;

vec2 share_at(vec3 root, vec3 eye) {
	// Height counts, as it does for the nodes' ranges: from a roof the trees below are far off.
	float away = distance(root, eye);
	return vec2(
		detail > 0.0 ? 1.0 - smoothstep(detail - blend, detail + blend, away) : 1.0,
		seen > 0.0 ? 1.0 - smoothstep(seen - blend * 4.0, seen, away) : 1.0);
}

bool is_gone(vec2 shares) {
	return shares.y <= 0.0 || (is_far ? shares.x >= 1.0 : shares.x <= 0.0);
}

// Interleaved gradient noise: even, and never the same in two neighbouring pixels.
float grain(vec2 at) {
	return fract(52.9829189 * fract(dot(at, vec2(0.06711056, 0.00583715))));
}

bool is_hidden(vec2 shares, vec2 at) {
	float g = grain(floor(at));
	bool near_here = g < shares.x;
	return near_here == is_far || (shares.y < 1.0 && grain(floor(at) + 37.0) >= shares.y);
}

vec3 swayed(vec3 at, vec3 root, float much, float time) {
	float hard = 0.09 + 0.38 * storm_wind;
	float t = time * (0.8 + 1.4 * storm_wind) + dot(root.xz, vec2(0.17, 0.13));
	float gust = sin(t) * 0.6 + sin(t * 2.3 + at.y * 0.35) * 0.4 + storm_wind * 0.8;
	return vec3(wind.x * gust, -abs(gust) * 0.12, wind.y * gust) * hard * much * sway;
}
