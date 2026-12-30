shader_type sky;
// No TIME here on purpose: a static sky lets Godot bake reflections only once.
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 zenith : source_color = vec3(0.17, 0.34, 0.60);
uniform vec3 horizon : source_color = vec3(0.70, 0.76, 0.76);
uniform vec3 ground : source_color = vec3(0.16, 0.18, 0.13);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.86, 0.62);
uniform float cloud_cover = 0.52;
uniform float dark = 0.0;      // 0 = day, 1 = night
uniform vec3 sun_at = vec3(0.4, 0.6, -0.6);   // set in steps: every change bakes the sky again
uniform float gloom = 0.0;     // 0 = clear, 1 = rain clouds

void sky() {
	float h = EYEDIR.y;
	vec3 c = mix(horizon, zenith, pow(clamp(h, 0.0, 1.0), 0.55));
	float s = 0.0;
	s = max(dot(EYEDIR, sun_at), 0.0);
	c += sun_tint * (pow(s, 6.0) * 0.16 + pow(s, 60.0) * 0.35);
	if (h > 0.01) {
		vec2 uv = EYEDIR.xz / (h + 0.18);
		float n = texture(tex_noise, uv * 0.10).r * 0.65 + texture(tex_noise, uv * 0.31 + 0.4).g * 0.35;
		float k = smoothstep(cloud_cover, cloud_cover + 0.28, n) * smoothstep(0.02, 0.22, h);
		float lit = smoothstep(cloud_cover + 0.45, cloud_cover, n);
		if (dark > 0.05) {
			vec3 cell = floor(EYEDIR * 150.0);
			float star = fract(sin(dot(cell, vec3(12.99, 78.23, 37.72))) * 43758.5);
			vec3 off = fract(EYEDIR * 150.0) - 0.5;
			c += vec3(0.9, 0.95, 1.0) * step(0.9965, star) * smoothstep(0.4, 0.05, length(off)) * dark * (1.0 - gloom) * smoothstep(0.02, 0.3, h) * 0.9;
		}
		vec3 cloud = mix(vec3(0.60, 0.64, 0.69), vec3(1.0, 0.97, 0.92), lit * (1.0 - gloom)) * mix(1.0, 0.72, gloom) * mix(1.0, 0.055, dark);
		c = mix(c, cloud + sun_tint * pow(s, 8.0) * 0.25, k * 0.85);
	}
	c = mix(c, ground * mix(1.0, 0.08, dark), smoothstep(0.0, -0.18, h));
	c += sun_tint * smoothstep(0.9994 - 0.0006 * dark, 0.9998 - 0.0006 * dark, s) * mix(6.0, 5.0, dark) * (1.0 - gloom);
	COLOR = c;
}
