shader_type sky;

void sky() {
	float h = max(EYEDIR.y, 0.0);
	vec3 c = mix(vec3(1.05, 1.02, 0.92), vec3(0.46, 0.66, 0.95), smoothstep(0.0, 0.6, h));
	vec3 s = normalize(vec3(-0.36, 0.52, 0.74));
	float d = max(dot(EYEDIR, s), 0.0);
	c += vec3(1.0, 0.8, 0.5) * (pow(d, 12.0) * 0.6 + pow(d, 900.0) * 30.0);
	COLOR = c;
}
