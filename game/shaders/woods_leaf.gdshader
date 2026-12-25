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
	world += vec3(sin(time_of_play * 2.9 + world.y * 2.1), sin(time_of_play * 3.3 + world.x * 1.9), cos(time_of_play * 2.6 + world.z * 2.2)) * 0.012 * sway;
	POSITION = snap(PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0), VIEWPORT_SIZE);
}

void fragment() {
	vec4 t = texture(albedo_map, UV);
	t.rgb = seen(t.rgb);
	vec2 texel = UV * vec2(textureSize(albedo_map, 0));
	vec2 across = dFdx(texel);
	vec2 down = dFdy(texel);
	float mip = max(0.5 * log2(max(dot(across, across), dot(down, down))), 0.0);
	if (t.a * (1.0 + mip * 0.25) < 0.45) {
		discard;
	}
	vec3 view = normalize(world - CAMERA_POSITION_WORLD);
	float glow = 0.35 + 0.9 * pow(max(dot(view, -sun_direction), 0.0), 3.0);
	ALBEDO = shown(t.rgb * COLOR.rgb * 2.0 * (ambient_at(world) * 1.1 + sun_color * sun_at(world) * glow * 0.45));
}
