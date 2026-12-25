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

void fragment() {
	vec3 albedo = texture(albedo_map, UV).rgb * COLOR.rgb * 2.0;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 n = normalize(world_normal);
	if (dot(n, view) < 0.0) {
		n = -n;
	}
	float puddle = 0.0;
	if (wet > 0.0) {
		float m = value_noise(world.xz * 0.33) * 0.65 + value_noise(world.xz * 1.1 + 7.0) * 0.35;
		puddle = smoothstep(0.60, 0.68, m) * step(0.9, n.y);
		albedo *= mix(1.0, 0.45, smoothstep(0.50, 0.66, m) * wet);
	}
	float g = mix(gloss, 0.85, puddle * wet);
	vec3 r = reflect(-view, n);
	float fresnel = 0.03 + 0.30 * pow(1.0 - max(dot(n, view), 0.12), 5.0);
	vec3 mirrored = ambient_at(kept_inside(world + r * 8.0)) * 0.6 + ambient_at(kept_inside(world + r * 3.0)) * 0.4;
	baked_sun = texture(sun_map, UV2).r;
	shine = g * fresnel * 6.0;
	vec3 indirect = texture(indirect_map, UV2).rgb;
	if (indoors < 0.5) {
		indirect = under_trees(indirect, world);
		baked_sun *= mix(1.0, sunbeam(world), canopy(world)) * leaf_light(world);
	}
	ALBEDO = albedo;
	EMISSION = albedo * indirect + mirrored * fresnel * g * 3.0;
	if (all(greaterThan(world, focus_low)) && all(lessThan(world, focus_high))) {
		float edge = pow(1.0 - max(dot(n, view), 0.0), 2.0);
		EMISSION += (albedo + 0.05) * vec3(1.0, 0.72, 0.36) * (0.10 + 0.05 * sin(time_of_play * 3.0) + 0.25 * edge);
	}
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
