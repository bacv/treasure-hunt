global uniform sampler3D sun_volume : repeat_disable, filter_linear;
global uniform sampler3D amb_volume : repeat_disable, filter_linear;
global uniform sampler3D dir_volume : repeat_disable, filter_linear;
global uniform vec3 volume_origin;
global uniform vec3 volume_size;
global uniform float ps1;
global uniform float time_of_play;
global uniform vec3 focus_low;
global uniform vec3 focus_high;

vec3 volume_uv(vec3 p) {
	vec3 q = vec3(p.x, -p.z, p.y);
	return (q - volume_origin) / volume_size;
}

float sun_at(vec3 p) {
	vec3 u = volume_uv(p);
	float inside = step(max(max(abs(u.x - 0.5), abs(u.y - 0.5)), abs(u.z - 0.5)), 0.5);
	return mix(1.0, textureLod(sun_volume, u, 0.0).r, inside);
}

vec3 ambient_at(vec3 p) {
	return textureLod(amb_volume, volume_uv(p), 0.0).rgb;
}

vec4 ambient_and_room(vec3 p) {
	return textureLod(amb_volume, volume_uv(p), 0.0);
}

vec3 ambient_towards(vec3 p, vec3 n) {
	vec3 u = volume_uv(p + n * 0.35);
	vec3 a = textureLod(amb_volume, u, 0.0).rgb;
	vec3 d = textureLod(dir_volume, u, 0.0).rgb;
	return a * max(1.0 + 1.6 * dot(d, n), 0.15);
}

vec4 snap(vec4 clip, vec2 viewport) {
	vec2 grid = viewport * 0.5;
	vec2 s = floor(clip.xy / clip.w * grid + 0.5) / grid * clip.w;
	return vec4(mix(clip.xy, s, ps1), clip.zw);
}
