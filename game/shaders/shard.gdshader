shader_type spatial;
render_mode unshaded, cull_disabled;

#include "light.gdshaderinc"

global uniform vec3 sun_color;
global uniform vec3 sun_direction;

varying vec3 world;
varying vec3 normal;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	normal = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 n = normalize(normal);
	float sun = sun_at(world + vec3(0.0, 0.05, 0.0));
	float spark = pow(abs(dot(reflect(-view, n), -sun_direction)), 24.0);
	ALBEDO = shown(vec3(0.62, 0.78, 0.70) * ambient_at(world + vec3(0.0, 0.1, 0.0)) * 1.3 + sun_color * sun * (0.10 + spark * 2.5));
}
