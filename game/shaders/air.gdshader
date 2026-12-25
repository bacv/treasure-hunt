shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, blend_premul_alpha, fog_disabled;

#include "light.gdshaderinc"

uniform sampler2D depth_map : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D blue_noise : repeat_enable, filter_nearest;
uniform float density = 0.013;
uniform float veil = 0.5;
uniform float reach = 42.0;
uniform int steps = 28;
global uniform vec3 sun_color;
global uniform vec3 sun_direction;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = textureLod(depth_map, SCREEN_UV, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(SCREEN_UV, depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec4 v = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 hit = (INV_VIEW_MATRIX * vec4(v.xyz / v.w, 1.0)).xyz;
	vec3 eye = CAMERA_POSITION_WORLD;
	vec3 ray = hit - eye;
	float far = length(ray);
	ray /= far;
	float len = min(far, reach);
	int count = min(steps, 5 + int(len * float(steps) * 0.05));
	float dt = len / float(count);
	ivec2 pixel = ivec2(FRAGCOORD.xy);
	ivec2 corner = pixel % 2;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float t = dt * texelFetch(blue_noise, pixel % ivec2(64), 0).r;
#else
	float t = dt * (float((corner.x ^ corner.y) * 2 + corner.y) + texelFetch(blue_noise, (pixel / 2) % ivec2(64), 0).r) * 0.25;
#endif
	float c = dot(ray, -sun_direction);
	float forward = 0.32 / pow(1.36 - 1.2 * c, 1.5);
	float phase = 0.30 + 0.55 * (1.0 - exp(-1.05 * forward / 0.55));
	vec3 light = vec3(0.0);
	float through = 1.0;
	vec4 ambient = vec4(0.0);
	for (int i = 0; i < count; i++) {
		vec3 p = eye + ray * t;
		vec3 drift = p * 0.35 + vec3(time_of_play * 0.03, time_of_play * 0.01, 0.0);
		float dust = 0.72 + 0.28 * sin(drift.x * 2.1 + sin(drift.y * 3.7)) * sin(drift.z * 2.6 + drift.y * 1.9);
		if ((i & 1) == 0) {
			ambient = ambient_and_room(p + ray * dt * 0.5);
		}
		float d = density * dust * mix(0.12, mix(1.25, 0.7, clamp(p.y / 9.0, 0.0, 1.0)), ambient.a);
		float absorb = exp(-d * dt);
		vec3 s = sun_color * sun_at(p) * phase * 0.5 + ambient.rgb * veil;
		light += through * (1.0 - absorb) * s;
		through *= absorb;
		t += dt;
	}
#if CURRENT_RENDERER != RENDERER_COMPATIBILITY
	vec4 air = vec4(light, through);
	vec2 side = vec2(1.0) - 2.0 * vec2(corner);
	float gap = abs(dFdxFine(len)) + abs(dFdyFine(len));
	float share = 1.0 - smoothstep(0.04, 0.12, gap / max(len, 0.5));
	vec4 row = air + 0.5 * side.x * dFdxFine(air);
	vec4 quad = row + 0.5 * side.y * dFdyFine(row);
	air = mix(air, quad, share);
	light = air.rgb;
	through = air.a;
#endif
	float beyond = depth > 0.0 ? max(far - reach, 0.0) : 60.0;
	float haze = 1.0 - exp(-min(beyond, 400.0) * 0.0024);
	float shade = max(canopy(eye), depth > 0.0 ? canopy(hit) * smoothstep(9.0, 24.0, far) * (1.0 - smoothstep(10.0, 26.0, hit.y)) : 0.0);
	light += through * haze * mix(vec3(0.50, 0.62, 0.72) + sun_color * 0.04 * forward, vec3(0.045, 0.075, 0.066), shade);
	through *= 1.0 - haze;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	light *= 0.45;
#endif
	ALBEDO = shown(light);
	ALPHA = 1.0 - through;
}
