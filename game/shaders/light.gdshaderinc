global uniform sampler3D sun_volume : repeat_disable, filter_linear;
global uniform sampler3D amb_volume : repeat_disable, filter_linear;
global uniform sampler3D dir_volume : repeat_disable, filter_linear;
global uniform vec3 volume_origin;
global uniform vec3 volume_size;
global uniform float ps1;
global uniform float time_of_play;
global uniform vec3 focus_low;
global uniform vec3 focus_high;

global uniform vec4 site;

float forest_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1, 0), vec2(127.1, 311.7)), dot(i + vec2(0, 1), vec2(127.1, 311.7)), dot(i + vec2(1, 1), vec2(127.1, 311.7)))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

float beyond_site(vec3 p) {
	return max(max(site.x - p.x, p.x - site.z), max(site.y - p.z, p.z - site.w));
}

float canopy(vec3 p) {
	return smoothstep(0.0, 15.0, beyond_site(p));
}

float sunbeam(vec3 p) {
	vec2 q = p.xz + vec2(-0.69, 1.42) * p.y;
	float gap = forest_noise(q * 0.31) * 0.65 + forest_noise(q * 0.9 + 7.0) * 0.35;
	return smoothstep(0.66, 0.78, gap);
}

vec3 volume_uv(vec3 p) {
	vec3 q = vec3(p.x, -p.z, p.y);
	return (q - volume_origin) / volume_size;
}

float sun_at(vec3 p) {
	vec3 u = volume_uv(p);
	float inside = step(max(max(abs(u.x - 0.5), abs(u.y - 0.5)), abs(u.z - 0.5)), 0.5);
	float sun = mix(1.0, textureLod(sun_volume, u, 0.0).r, inside);
	float shade = canopy(p) * (1.0 - smoothstep(13.0, 24.0, p.y));
	return shade > 0.0 ? sun * mix(1.0, sunbeam(p), shade) : sun;
}

vec3 under_trees(vec3 light, vec3 p) {
	float shade = canopy(p);
	return shade > 0.0 ? mix(light, mix(vec3(0.050, 0.082, 0.062), vec3(0.30, 0.40, 0.30), smoothstep(9.0, 26.0, p.y)), shade) : light;
}

vec3 ambient_at(vec3 p) {
	return under_trees(textureLod(amb_volume, volume_uv(p), 0.0).rgb, p);
}

vec4 ambient_and_room(vec3 p) {
	vec4 a = textureLod(amb_volume, volume_uv(p), 0.0);
	return vec4(under_trees(a.rgb, p), a.a);
}

vec3 ambient_towards(vec3 p, vec3 n) {
	vec3 u = volume_uv(p + n * 0.35);
	vec3 a = under_trees(textureLod(amb_volume, u, 0.0).rgb, p);
	vec3 d = textureLod(dir_volume, u, 0.0).rgb;
	return a * max(1.0 + 1.6 * dot(d, n), 0.15);
}

vec4 snap(vec4 clip, vec2 viewport) {
	vec2 grid = viewport * 0.5;
	vec2 s = floor(clip.xy / clip.w * grid + 0.5) / grid * clip.w;
	return vec4(mix(clip.xy, s, ps1), clip.zw);
}
