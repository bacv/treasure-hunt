shader_type canvas_item;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_nearest;
uniform float ps1 = 0.0;
uniform float grain = 0.035;
uniform float vignette = 0.32;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 cells = vec2(426.0, 240.0);
	vec2 uv = mix(SCREEN_UV, (floor(SCREEN_UV * cells) + 0.5) / cells, ps1);
	vec3 c = textureLod(screen, uv, 0.0).rgb;
	vec2 q = SCREEN_UV - 0.5;
	c *= 1.0 - vignette * dot(q, q) * 1.8;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, c * vec3(0.94, 1.02, 0.97), 1.0 - smoothstep(0.0, 0.45, l));
	c = mix(c, c * vec3(1.03, 1.0, 0.93), smoothstep(0.35, 1.0, l));
	c += (hash(floor(FRAGCOORD.xy) + fract(TIME) * 91.0) - 0.5) * grain * (1.0 - l * 0.7);
	if (ps1 > 0.5) {
		ivec2 b = ivec2(floor(SCREEN_UV * cells)) % ivec2(4);
		int bayer[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
		float d = (float(bayer[b.y * 4 + b.x]) + 0.5) / 16.0 - 0.5;
		c = floor(c * 31.0 + d + 0.5) / 31.0;
	}
	COLOR = vec4(c, 1.0);
}
