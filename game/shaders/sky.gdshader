shader_type sky;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float cloud(vec2 p) {
	float sum = 0.0;
	float size = 0.5;
	for (int i = 0; i < 5; i++) {
		sum += noise(p) * size;
		p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p;
		size *= 0.5;
	}
	return sum;
}

void sky() {
	float h = max(EYEDIR.y, 0.0);
	vec3 c = mix(vec3(0.98, 0.98, 0.94), vec3(0.26, 0.48, 0.86), smoothstep(-0.02, 0.5, h));
	vec3 s = normalize(vec3(-0.36, 0.52, 0.74));
	float d = max(dot(EYEDIR, s), 0.0);
	if (h > 0.01) {
		vec2 p = EYEDIR.xz / (h + 0.12) * vec2(1.1, 2.0);
		float cover = smoothstep(0.44, 0.78, cloud(p + cloud(p * 0.7) * 0.8)) * smoothstep(0.02, 0.22, h);
		c = mix(c, vec3(1.12, 1.07, 0.98) + vec3(0.7, 0.5, 0.3) * pow(d, 6.0), cover * 0.85);
	}
	c += vec3(1.0, 0.8, 0.5) * (pow(d, 12.0) * 0.6 + pow(d, 900.0) * 30.0);
	COLOR = c;
}
