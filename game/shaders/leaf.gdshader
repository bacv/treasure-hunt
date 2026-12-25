shader_type spatial;
render_mode cull_disabled, ambient_light_disabled, specular_disabled;

#include "light.gdshaderinc"

uniform sampler2D albedo_map : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float translucency = 0.6;
uniform float sway = 0.0;

varying vec3 world;
varying float sun;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = 0.55 + 0.45 * sin(time_of_play * 0.37 + w.x * 0.05);
	w.x += (sin(time_of_play * 1.3 + w.z * 0.7 + w.y) * 0.035 + sin(time_of_play * 3.1 + w.x * 2.3 + w.y * 3.0) * 0.010) * sway * gust;
	w.z += (cos(time_of_play * 1.1 + w.x * 0.8 + w.y) * 0.035 + cos(time_of_play * 2.7 + w.z * 2.6) * 0.010) * sway * gust;
	world = w;
	POSITION = snap(PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0), VIEWPORT_SIZE);
}

void fragment() {
	vec4 t = texture(albedo_map, UV);
	t.rgb = seen(t.rgb);
	vec2 texel = UV * vec2(textureSize(albedo_map, 0));
	vec2 across = dFdx(texel);
	vec2 down = dFdy(texel);
	float mip = max(0.5 * log2(max(dot(across, across), dot(down, down))), 0.0);
	if (t.a * (1.0 + mip * 0.28) < 0.5) {
		discard;
	}
	vec3 albedo = t.rgb * COLOR.rgb * 2.0;
	vec3 view = normalize(CAMERA_POSITION_WORLD - world);
	sun = sun_at(world) * mix(1.0, 0.35 + 0.65 * dapple(world), crown_cover(world));
	ALBEDO = shown(albedo);
	EMISSION = shown(albedo * (ambient_at(world + view * 0.4) * (1.0 - translucency * 0.5) + ambient_at(world - view * 0.6) * translucency * 0.7));
}

void light() {
	float facing = abs(dot(NORMAL, LIGHT));
	float through = max(dot(-VIEW, LIGHT), 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * (LIGHT_IS_DIRECTIONAL ? sun : 1.0) * ATTENUATION * (0.25 + 0.55 * facing + translucency * 1.1 * pow(through, 3.0));
}
