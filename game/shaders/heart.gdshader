shader_type spatial;
render_mode unshaded, cull_back;

#include "light.gdshaderinc"

uniform float flare = 1.0;

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	float facing = max(dot(NORMAL, VIEW), 0.0);
	float edge = pow(1.0 - facing, 2.2);
	float vein = 0.5 + 0.5 * sin(at.y * 34.0 + sin(at.x * 27.0) * 2.0 + TIME * 1.3);
	vec3 core = mix(vec3(1.6, 0.52, 0.10), vec3(2.6, 1.55, 0.55), facing * facing);
	ALBEDO = shown((core * (0.7 + 0.5 * vein) + vec3(1.0, 0.92, 0.75) * edge * 1.6) * flare);
}
