shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, specular_disabled, unshaded, depth_draw_never, blend_mix;

#include "light.gdshaderinc"

uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
global uniform vec3 sun_color;
global uniform vec3 sun_direction;

varying vec3 world;
varying vec3 world_normal;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	POSITION = snap(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), VIEWPORT_SIZE);
}

void fragment() {
	vec4 t = texture(albedo_map, UV);
	t.rgb = seen(t.rgb);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 n = normalize(world_normal);
	n *= sign(dot(n, view));
	vec3 near = ambient_at(world + n * 0.8);
	vec3 far = ambient_at(world - n * 1.2);
	float back = max(dot(-n, -sun_direction), 0.0) * sun_at(world - n * 0.6);
	float front = max(dot(n, -sun_direction), 0.0) * sun_at(world + n * 0.6);
	float glare = pow(max(dot(-view, -sun_direction), 0.0), 6.0);
	vec3 lit = near * 0.8 + far * 0.9 + sun_color * (front * 0.6 + back * (0.16 + 0.9 * glare));
	float fresnel = 0.04 + 0.96 * pow(1.0 - max(dot(n, view), 0.0), 5.0);
	vec3 mirrored = ambient_at(world + reflect(-view, n) * 4.0);
	float a = clamp(t.a, 0.0, 1.0);
	ALBEDO = shown(mix(t.rgb * lit * COLOR.rgb * 2.0, mirrored, fresnel * 0.7));
	ALPHA = clamp(a + fresnel * 0.6, 0.0, 1.0);
}
