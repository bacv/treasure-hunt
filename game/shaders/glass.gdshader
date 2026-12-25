shader_type spatial;
render_mode cull_back, unshaded, depth_draw_always;

#include "light.gdshaderinc"

uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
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
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	vec3 n = normalize(world_normal);
	float facing = max(dot(n, view), 0.0);
	vec3 tint = COLOR.rgb * 2.0;
	tint /= max(max(tint.r, tint.g), max(tint.b, 0.05));
	float thick = 1.0 + 1.8 * pow(1.0 - facing, 1.5);
	vec3 through = pow(max(tint, vec3(0.03)), vec3(thick)) * mix(0.80, 1.0, seen(texture(albedo_map, UV).rrr).r);
	vec2 bend = (VIEW_MATRIX * vec4(n, 0.0)).xy * vec2(-0.045, 0.045);
	vec3 behind = seen(textureLod(screen, clamp(SCREEN_UV + bend, 0.002, 0.998), 1.2).rgb);
	vec3 inside = refract(-view, n, 0.75);
	float sun = sun_at(world + n * 0.12);
	float focus = pow(max(dot(inside, -sun_direction), 0.0), 3.0);
	vec3 glow = ambient_at(world + inside * 0.8) * 0.35 + sun_color * sun * (0.05 + 0.55 * focus);
	vec3 r = reflect(-view, n);
	float fresnel = 0.05 + 0.60 * pow(1.0 - facing, 4.0);
	vec3 mirrored = ambient_at(world + r * 2.5) * 1.2;
	float spark = pow(max(dot(r, -sun_direction), 0.0), 180.0) * sun * 6.0;
	ALBEDO = through * (behind * 0.92 + glow) + mirrored * fresnel + sun_color * spark;
	if (all(greaterThan(world, focus_low)) && all(lessThan(world, focus_high))) {
		ALBEDO += tint * vec3(1.0, 0.72, 0.36) * 0.05;
	}
	ALBEDO = shown(ALBEDO);
}
