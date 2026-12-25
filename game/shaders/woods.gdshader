shader_type spatial;
render_mode unshaded, cull_back;

#include "light.gdshaderinc"

uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
global uniform vec3 sun_color;
global uniform vec3 sun_direction;

varying vec3 world;
varying vec3 normal;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
	POSITION = snap(PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0), VIEWPORT_SIZE);
}

void fragment() {
	vec3 albedo = seen(texture(albedo_map, UV).rgb) * COLOR.rgb * 2.0;
	vec3 n = normalize(normal);
	float near_ground = smoothstep(2.4, 0.0, world.y + 0.5 * forest_noise(world.xz * 3.0 + world.y));
	float stain = forest_noise(vec2(atan(n.x, n.z) * 3.0, world.y * 0.35)) * 0.6 + forest_noise(world.xz * 2.0 + world.y * 1.3) * 0.4;
	albedo *= mix(0.55, 1.25, stain) * mix(1.0, 0.55, near_ground);
	float moss = smoothstep(0.1, 0.8, n.y * 0.7 - n.z * 0.5 + 0.35 * sin(world.y * 2.3 + world.x)) * smoothstep(5.0, 0.0, world.y);
	albedo = mix(albedo, vec3(0.10, 0.15, 0.04), moss * 0.6);
	float sun = sun_at(world + n * 0.1) * leaf_light(world) * max(dot(n, -sun_direction), 0.0);
	ALBEDO = shown(albedo * (ambient_at(world) * (0.75 + 0.45 * n.y) + sun_color * sun));
}
