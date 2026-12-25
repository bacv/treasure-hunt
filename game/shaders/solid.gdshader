shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, specular_disabled;

#include "light.gdshaderinc"

uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D sun_map : source_color, repeat_disable, filter_linear;
uniform sampler2D indirect_map : repeat_disable, filter_linear;
uniform float gloss = 0.0;
uniform float wet = 0.0;
uniform float indoors = 0.0;
uniform vec3 room_low = vec3(-22.0, 0.0, -10.0);
uniform vec3 room_high = vec3(22.0, 9.0, 10.0);

varying vec3 world;
varying vec3 world_normal;
varying float baked_sun;
varying float shine;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	POSITION = snap(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), VIEWPORT_SIZE);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(dot(i, vec2(127.1, 311.7)), dot(i + vec2(1.0, 0.0), vec2(127.1, 311.7)), dot(i + vec2(0.0, 1.0), vec2(127.1, 311.7)), dot(i + vec2(1.0), vec2(127.1, 311.7)))) * 43758.5453);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

vec3 kept_inside(vec3 p) {
	return mix(p, clamp(p, room_low + 1.0, room_high - 1.0), indoors);
}

vec3 seen_in_water(vec3 p, vec3 r) {
	vec3 t = max((room_low - p) / r, (room_high - p) / r);
	float reach = min(min(abs(t.x), abs(t.z)), abs(t.y));
	vec3 hit = p + r * reach;
	vec3 there = ambient_at(kept_inside(hit));
	float along = abs(t.x) < abs(t.z) ? hit.z : hit.x;
	float bay = smoothstep(0.10, 0.14, fract(along / 4.4)) * (1.0 - smoothstep(0.82, 0.86, fract(along / 4.4)));
	float band = smoothstep(1.3, 1.5, hit.y) * (1.0 - smoothstep(0.72, 0.76, hit.y / room_high.y));
	vec2 pane = abs(fract(vec2(along, hit.y) / 0.55) - 0.5);
	float glass = 1.0 - smoothstep(0.42, 0.47, max(pane.x, pane.y));
	float lit = smoothstep(0.10, 0.45, dot(there, vec3(0.3, 0.6, 0.1)));
	return there * (0.5 + 5.0 * bay * band * glass * lit);
}

void fragment() {
	vec3 albedo = seen(texture(albedo_map, UV).rgb) * COLOR.rgb * 2.0;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 n = normalize(world_normal);
	if (dot(n, view) < 0.0) {
		n = -n;
	}
	float puddle = 0.0;
	if (wet > 0.0) {
		float m = value_noise(world.xz * 0.33) * 0.65 + value_noise(world.xz * 1.1 + 7.0) * 0.35;
		puddle = smoothstep(0.54, 0.57, m) * step(0.9, n.y) * step(0.01, wet);
		albedo *= mix(1.0, 0.42, smoothstep(0.42, 0.56, m) * min(wet * 1.5, 1.0));
	}
	if (indoors > 0.5) {
		float side = world.x * n.z - world.z * n.x;
		float upright = 1.0 - smoothstep(0.2, 0.5, abs(n.y));
		float blot = value_noise(vec2(side, world.y) * 0.7 + world.xz * 0.13);
		float run = value_noise(vec2(side * 5.0, world.y * 0.35)) * value_noise(vec2(side * 1.3 + 4.0, world.y * 0.2));
		float foot = 1.0 - smoothstep(0.05, 0.5 + blot * 0.9, world.y);
		float stain = value_noise(world.xz * 0.8 + 3.0) * value_noise(world.xz * 2.7);
		float dirt = mix(smoothstep(0.22, 0.55, stain) * 0.45, clamp(smoothstep(0.20, 0.50, run) * 0.55 + foot * 0.45 + smoothstep(0.55, 0.85, blot) * 0.25, 0.0, 0.75), upright);
		albedo *= mix(vec3(1.0), vec3(0.42, 0.36, 0.28), dirt);
	}
	if (indoors < 0.5) {
		float side = world.x * n.z - world.z * n.x;
		float upright = 1.0 - smoothstep(0.2, 0.5, abs(n.y));
		float blot = value_noise(vec2(side, world.y) * 0.45 + 5.0) * 0.6 + value_noise(vec2(side, world.y) * 1.7) * 0.4;
		float run = value_noise(vec2(side * 3.5, world.y * 0.25)) * value_noise(vec2(side * 0.9 + 4.0, world.y * 0.15 + 2.0));
		float foot = 1.0 - smoothstep(0.1, 0.5 + blot * 1.8, world.y);
		float soot = clamp(smoothstep(0.18, 0.50, run) * 0.6 + smoothstep(0.45, 0.75, blot) * 0.4, 0.0, 0.75);
		albedo *= mix(vec3(1.0), vec3(0.24, 0.21, 0.20), min(soot * 1.35 + 0.12, 0.85) * upright);
		float grey = dot(albedo, vec3(0.3, 0.6, 0.1));
		float bleached = smoothstep(0.60, 0.85, value_noise(vec2(side, world.y) * 0.3 + 11.0)) * 0.35;
		albedo = mix(albedo, vec3(grey) * vec3(1.15, 1.08, 0.98), bleached * upright);
		float flat_moss = smoothstep(0.50, 0.72, value_noise(world.xz * 0.55) * 0.6 + value_noise(world.xz * 2.3) * 0.4) * step(0.001, wet) * step(0.7, n.y);
		float moss = max(foot * 0.7 * upright, flat_moss * 0.8);
		albedo = mix(albedo, vec3(0.085, 0.115, 0.035) * (0.6 + 0.8 * value_noise(world.xz * 9.0 + world.y * 7.0)), moss);
	}
	if (indoors < 0.5) {
		albedo = bank(albedo, world, n.y);
		float lawn = smoothstep(0.7, 0.9, n.y) * smoothstep(1.0, 1.12, albedo.g / max(albedo.r, 0.001));
		float worn = value_noise(world.xz * 0.21 + 2.0) * 0.6 + value_noise(world.xz * 1.3) * 0.4;
		float tuft = value_noise(world.xz * 5.5) * 0.5 + value_noise(world.xz * 17.0) * 0.5;
		vec3 turf = mix(vec3(0.34, 0.42, 0.30), vec3(0.80, 0.74, 0.58), smoothstep(0.30, 0.72, worn)) * mix(0.60, 1.25, tuft);
		albedo *= mix(vec3(1.0), turf, lawn);
	}
	float g = mix(gloss, 0.85, puddle * wet);
	vec3 r = reflect(-view, n);
	float fresnel = 0.03 + 0.30 * pow(1.0 - max(dot(n, view), 0.12), 5.0);
	vec3 mirrored = ambient_at(kept_inside(world + r * 8.0)) * 0.6 + ambient_at(kept_inside(world + r * 3.0)) * 0.4;
	baked_sun = seen(texture(sun_map, UV2).rrr).r;
	shine = g * fresnel * 6.0;
	vec3 indirect = lifted(texture(indirect_map, UV2).rgb);
	if (indoors < 0.5) {
		indirect = under_trees(indirect, world);
		baked_sun *= mix(1.0, sunbeam(world), canopy(world)) * leaf_light(world);
	}
	vec3 water = vec3(0.0);
	if (puddle > 0.0 && indoors > 0.5) {
		float ripple = value_noise(world.xz * 6.0) - 0.5;
		vec3 up = normalize(vec3(ripple * 0.015, 1.0, ripple * 0.012));
		float mirror = 0.03 + 0.97 * pow(1.0 - max(dot(up, view), 0.0), 4.0);
		water = seen_in_water(world, reflect(-view, up)) * mirror * puddle;
		albedo *= 1.0 - 0.6 * puddle;
	}
	ALBEDO = albedo;
	EMISSION = albedo * indirect + mirrored * fresnel * g * 3.0 * (1.0 - puddle * indoors) + water;
	if (all(greaterThan(world, focus_low)) && all(lessThan(world, focus_high))) {
		float edge = pow(1.0 - max(dot(n, view), 0.0), 2.0);
		EMISSION += (albedo + 0.05) * vec3(1.0, 0.72, 0.36) * (0.10 + 0.05 * sin(time_of_play * 3.0) + 0.25 * edge);
	}
	ALBEDO = shown(ALBEDO);
	EMISSION = shown(EMISSION);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}

void light() {
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * ATTENUATION * max(dot(NORMAL, LIGHT), 0.0);
	} else {
	float s = baked_sun * ATTENUATION;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * s;
	vec3 h = normalize(LIGHT + VIEW);
	SPECULAR_LIGHT += LIGHT_COLOR / PI * s * shine * pow(max(dot(NORMAL, h), 0.0), 90.0);
	}
}
