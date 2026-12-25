shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;

#include "light.gdshaderinc"

uniform vec3 tint : source_color = vec3(1.0);
uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap;
uniform float textured = 0.0;
uniform float highlight = 0.0;
uniform float cloth = 0.0;
uniform float ragged = 0.0;

varying vec3 world;
varying vec3 world_normal;
varying float sun;
varying vec3 local;

float hash3(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 a = vec4(hash3(i), hash3(i + vec3(1, 0, 0)), hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)));
	vec4 b = vec4(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)));
	vec4 c = mix(a, b, f.z);
	vec2 d = mix(c.xz, c.yw, f.x);
	return mix(d.x, d.y, f.y);
}

void vertex() {
	local = VERTEX;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	POSITION = snap(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), VIEWPORT_SIZE);
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 albedo = COLOR.rgb * seen(tint) * mix(vec3(1.0), seen(texture(albedo_map, UV).rgb), textured);
	if (ragged > 0.0) {
		vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
		vec2 e = min(UV, 1.0 - UV) * size;
		float bite = noise3(world * 9.0) * 0.6 + noise3(world * 31.0) * 0.4;
		float streak = noise3(vec3(local.x * size.x * 1.5, local.y * size.y * 40.0, ragged));
		if (min(e.x * 0.7, e.y) < bite * 0.13 || streak * 0.6 + bite * 0.4 > 0.86) {
			discard;
		}
		albedo *= 0.80 + 0.35 * streak;
	}
	if (cloth > 0.0) {
		float folds = noise3(local * vec3(22.0, 8.0, 22.0)) * 0.65 + noise3(local * vec3(55.0, 30.0, 55.0)) * 0.35;
		float grain = noise3(local * 260.0);
		albedo *= mix(1.0, (0.62 + 0.62 * folds) * (0.86 + 0.28 * grain), cloth);
	}
	if (cloth > 0.0) {
		float soil = noise3(local * 7.0) * 0.6 + noise3(local * 19.0) * 0.4;
		albedo = mix(albedo, albedo * vec3(0.55, 0.47, 0.38), smoothstep(0.42, 0.68, soil));
		albedo *= 0.62 * (0.72 + 0.28 * smoothstep(-0.5, 0.9, n.y));
	}
	sun = sun_at(world + n * 0.12) * leaf_light(world);
	float rim = pow(1.0 - max(dot(n, view), 0.0), 3.0);
	ALBEDO = shown(albedo);
	EMISSION = shown(albedo * ambient_towards(world, n) + ambient_at(world - view * 1.5) * rim * 0.10 + vec3(1.0, 0.8, 0.45) * highlight * (0.015 + rim * 0.12));
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * max(dot(NORMAL, LIGHT), 0.0) * (LIGHT_IS_DIRECTIONAL ? sun : 1.0) * ATTENUATION;
}
