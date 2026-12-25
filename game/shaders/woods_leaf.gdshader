shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;

#include "light.gdshaderinc"

uniform sampler2D albedo_map : source_color, repeat_disable, filter_linear_mipmap;
uniform float sway = 1.0;
global uniform vec3 sun_color;
global uniform vec3 sun_direction;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float bend = sway * clamp(VERTEX.y * 0.05, 0.02, 0.14);
	world.x += sin(time_of_play * 0.9 + world.z * 0.35 + world.y * 0.2) * bend;
	world.z += cos(time_of_play * 0.7 + world.x * 0.31) * bend;
	POSITION = snap(PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0), VIEWPORT_SIZE);
}

void fragment() {
	vec4 t = texture(albedo_map, UV);
	if (t.a < 0.42) {
		discard;
	}
	vec3 view = normalize(world - CAMERA_POSITION_WORLD);
	float glow = 0.35 + 0.9 * pow(max(dot(view, -sun_direction), 0.0), 3.0);
	ALBEDO = t.rgb * COLOR.rgb * 2.0 * (ambient_at(world) * 1.1 + sun_color * sun_at(world) * glow * 0.45);
}
