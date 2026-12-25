shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always;

#include "light.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
global uniform vec3 sun_color;
global uniform vec3 sun_direction;

varying vec3 world;

float ripple(vec2 p) {
	return sin(p.x * 2.1 + sin(p.y * 1.7)) * 0.5 + sin(p.x * 4.7 - p.y * 3.1) * 0.3 + sin(p.y * 7.3 + p.x * 1.9) * 0.2;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 q = vec2(UV.x * 1.6 - time_of_play * 0.9, UV.y * 5.0);
	float e = 0.08;
	float h = ripple(q) + 0.5 * ripple(q * 2.3 + 4.0);
	vec2 slope = vec2(ripple(q + vec2(e, 0.0)) + 0.5 * ripple((q + vec2(e, 0.0)) * 2.3 + 4.0) - h, ripple(q + vec2(0.0, e)) + 0.5 * ripple((q + vec2(0.0, e)) * 2.3 + 4.0) - h) / e;
	vec3 n = normalize(vec3(-slope.x * 0.055, 1.0, slope.y * 0.055));
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	float sun = sun_at(world + vec3(0.0, 0.3, 0.0));
	vec3 ambient = ambient_at(world + vec3(0.0, 0.8, 0.0));
	vec3 bed = textureLod(screen, clamp(SCREEN_UV + n.xz * 0.12, 0.002, 0.998), 1.0).rgb;
	float fresnel = 0.05 + 0.85 * pow(1.0 - max(dot(n, view), 0.0), 4.0);
	vec3 r = reflect(-view, n);
	float shade = canopy(world);
	vec3 sky = mix(vec3(0.62, 0.78, 0.95), vec3(0.03, 0.05, 0.035), shade * 0.85) * (0.6 + 0.4 * r.y);
	float spark = pow(max(dot(r, -sun_direction), 0.0), 220.0) * 9.0 * sun;
	float foam = smoothstep(1.05, 1.45, h) * 0.12;
	ALBEDO = bed * vec3(0.55, 0.70, 0.60) * (1.0 - fresnel) + sky * fresnel + sun_color * spark + (ambient + sun_color * sun * 0.2) * foam;
}
