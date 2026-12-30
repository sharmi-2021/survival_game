shader_type sky;
// No TIME here on purpose: a static sky lets Godot bake reflections only once.
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 zenith : source_color = vec3(0.17, 0.34, 0.60);
uniform vec3 horizon : source_color = vec3(0.70, 0.76, 0.76);
uniform vec3 ground : source_color = vec3(0.16, 0.18, 0.13);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.86, 0.62);
uniform float cloud_cover = 0.52;

void sky() {
	float h = EYEDIR.y;
	vec3 c = mix(horizon, zenith, pow(clamp(h, 0.0, 1.0), 0.55));
	float s = 0.0;
	if (LIGHT0_ENABLED) {
		s = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		c += sun_tint * (pow(s, 6.0) * 0.16 + pow(s, 60.0) * 0.35);
	}
	if (h > 0.01) {
		vec2 uv = EYEDIR.xz / (h + 0.18);
		float n = texture(tex_noise, uv * 0.10).r * 0.65 + texture(tex_noise, uv * 0.31 + 0.4).g * 0.35;
		float k = smoothstep(cloud_cover, cloud_cover + 0.28, n) * smoothstep(0.02, 0.22, h);
		float lit = smoothstep(cloud_cover + 0.45, cloud_cover, n);
		c = mix(c, mix(vec3(0.60, 0.64, 0.69), vec3(1.0, 0.97, 0.92), lit) + sun_tint * pow(s, 8.0) * 0.25, k * 0.85);
	}
	c = mix(c, ground, smoothstep(0.0, -0.18, h));
	c += sun_tint * smoothstep(0.9994, 0.9998, s) * 6.0;
	COLOR = c;
}
