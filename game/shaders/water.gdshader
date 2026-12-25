shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always;

#include "light.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D depth_map : hint_depth_texture, repeat_disable, filter_nearest;
global uniform vec3 sun_color;
global uniform vec3 sun_direction;
global uniform float mirror;

varying vec3 world;

float ripple(vec2 q) {
	float slow = forest_noise(vec2(q.x * 0.9 - time_of_play * 0.55, q.y * 4.5));
	float fine = forest_noise(vec2(q.x * 3.1 - time_of_play * 1.15, q.y * 14.0 + slow * 1.5));
	float thin = forest_noise(vec2(q.x * 8.0 - time_of_play * 1.7, q.y * 36.0 - time_of_play * 0.3));
	return slow * 0.55 + fine * 0.32 + thin * 0.13;
}

vec3 seen_at(vec2 uv, mat4 from_clip, mat4 from_view) {
	float depth = textureLod(depth_map, uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	depth = depth * 2.0 - 1.0;
#endif
	vec4 v = from_clip * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return (from_view * vec4(v.xyz / v.w, 1.0)).xyz;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 toward = world - CAMERA_POSITION_WORLD;
	float away = length(toward);
	vec3 ray = toward / away;
	float e = 0.05;
	float h = ripple(UV);
	vec2 slope = vec2(ripple(UV + vec2(e, 0.0)) - h, ripple(UV + vec2(0.0, e / 4.8)) - h) / e;
	float calm = 1.0 / (1.0 + away * 0.09);
	vec3 n = normalize(vec3(-slope.x * 0.045 * calm, 1.0, slope.y * 0.045 * calm));

	vec3 floor_here = seen_at(SCREEN_UV, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float deep = max(world.y - floor_here.y, 0.0);
	vec2 bent = clamp(SCREEN_UV + n.xz * 0.35 * smoothstep(0.0, 0.3, deep) / (1.0 + away * 0.15), 0.002, 0.998);
	vec3 bottom = seen_at(bent, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	if (bottom.y > world.y) {
		bent = SCREEN_UV;
		bottom = floor_here;
	}
	deep = max(world.y - bottom.y, 0.0);
	float path = min(distance(bottom, world), 4.0);
	vec3 bed = seen(textureLod(screen, bent, 0.0).rgb);

	float sun = sun_at(world + vec3(0.0, 0.3, 0.0)) * leaf_light(world);
	vec3 ambient = ambient_at(world + vec3(0.0, 0.8, 0.0));
	vec3 clear = exp(-path * vec3(2.6, 1.5, 2.1));
	vec3 murk = vec3(0.050, 0.068, 0.036) * (ambient + sun_color * sun * 0.22);
	vec3 under = bed * mix(vec3(1.0), vec3(0.62, 0.66, 0.58), smoothstep(0.0, 0.05, deep)) * clear + murk * (1.0 - clear);

	vec3 r = reflect(ray, n);
	r.y = max(r.y, 0.02);
	r = normalize(r);
	float shade = canopy(world);
	float trees = 1.0 - smoothstep(0.16, 0.42 + 0.3 * shade, r.y + 0.10 * (forest_noise(r.xz * 14.0) - 0.5));
	vec3 wood = mix(vec3(0.050, 0.075, 0.038), vec3(0.020, 0.032, 0.022), shade);
	vec3 sky = mix(vec3(0.62, 0.74, 0.86), vec3(0.42, 0.58, 0.82), smoothstep(0.1, 0.8, r.y));
	vec3 mirrored = mix(sky, wood, max(trees, shade * 0.75));
	mat4 to_clip = PROJECTION_MATRIX * VIEW_MATRIX;
	float width = 0.35;
	float t = 0.25 + width * fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	for (int i = 0; i < int(mirror); i++) {
		vec3 p = world + r * t;
		vec4 c = to_clip * vec4(p, 1.0);
		vec2 uv = c.xy / c.w * 0.5 + 0.5;
		if (c.w <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
			break;
		}
		float there = distance(seen_at(uv, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX), CAMERA_POSITION_WORLD);
		float here = distance(p, CAMERA_POSITION_WORLD);
		if (there < here && here - there < width * 2.0 + 0.6) {
			vec2 rim = smoothstep(vec2(0.0), vec2(0.08), uv) * smoothstep(vec2(0.0), vec2(0.08), 1.0 - uv);
			mirrored = mix(mirrored, min(seen(textureLod(screen, uv, 1.0).rgb), vec3(1.5)), rim.x * rim.y);
			break;
		}
		width *= 1.22;
		t += width;
	}
	float fresnel = 0.03 + 0.80 * pow(1.0 - max(dot(n, -ray), 0.0), 4.0);
	float spark = pow(max(dot(r, -sun_direction), 0.0), 420.0) * 7.0 * sun;
	float cover = smoothstep(0.01, 0.10, deep);
	ALBEDO = shown(mix(bed, under * (1.0 - fresnel) + mirrored * fresnel + sun_color * spark, cover));
}
