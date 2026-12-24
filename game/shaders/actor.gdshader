shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;

#include "light.gdshaderinc"

uniform vec3 tint : source_color = vec3(1.0);
uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap;
uniform float textured = 0.0;
uniform float highlight = 0.0;

varying vec3 world;
varying vec3 world_normal;
varying float sun;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	POSITION = snap(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), VIEWPORT_SIZE);
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 albedo = COLOR.rgb * tint * mix(vec3(1.0), texture(albedo_map, UV).rgb, textured);
	sun = sun_at(world + n * 0.12);
	float rim = pow(1.0 - max(dot(n, view), 0.0), 3.0);
	ALBEDO = albedo;
	EMISSION = albedo * ambient_towards(world, n) + ambient_at(world - view * 1.5) * rim * 0.10 + vec3(1.0, 0.8, 0.45) * highlight * (0.015 + rim * 0.12);
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * max(dot(NORMAL, LIGHT), 0.0) * sun * ATTENUATION;
}
