shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, shadows_disabled;

#include "light.gdshaderinc"

uniform vec3 span = vec3(12.0, 6.0, 12.0);
global uniform vec3 sun_color;
global uniform vec3 sun_direction;

varying flat vec3 glow;
varying vec2 at;

void vertex() {
	vec3 home = INSTANCE_CUSTOM.xyz * span;
	float own = INSTANCE_CUSTOM.w;
	vec3 drift = vec3(sin(time_of_play * 0.11 + own * 40.0) * 0.5 + time_of_play * 0.05, sin(time_of_play * 0.17 + own * 25.0) * 0.25 - time_of_play * 0.02, cos(time_of_play * 0.09 + own * 60.0) * 0.5);
	vec3 low = CAMERA_POSITION_WORLD - span * 0.5;
	vec3 p = low + mod(home + drift - low, span);
	vec4 room = ambient_and_room(p);
	float sun = sun_at(p);
	vec3 view = p - CAMERA_POSITION_WORLD;
	float far = length(view);
	float c = max(dot(view / far, -sun_direction), 0.0);
	float near = smoothstep(0.4, 1.2, far) * (1.0 - smoothstep(4.0, 6.0, far));
	float wink = 0.55 + 0.45 * sin(time_of_play * (0.8 + own * 2.0) + own * 90.0);
	glow = (sun_color * sun * (0.5 + 2.0 * c * c) + room.rgb * 0.25) * near * wink * mix(0.25, 1.0, room.a);
	float size = (0.005 + 0.007 * own * own) * step(0.004, dot(glow, vec3(0.33)));
	vec3 side = vec3(INV_VIEW_MATRIX[0].xyz);
	vec3 up = vec3(INV_VIEW_MATRIX[1].xyz);
	at = VERTEX.xy * 2.0;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p + (side * VERTEX.x + up * VERTEX.y) * size * 2.0, 1.0);
}

void fragment() {
	float r = dot(at, at);
	ALBEDO = shown(glow * max(1.0 - r, 0.0));
}
