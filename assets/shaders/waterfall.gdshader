shader_type spatial;
render_mode cull_disabled;
#include "res://assets/shaders/night.gdshaderinc"
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;

void fragment() {
	// UV.x across the fall (0..1), UV.y down it (0..1)
	float y = UV.y * UV.y * 0.55 + UV.y * 0.75; // water stretches as it speeds up
	float s1 = texture(tex_noise, vec2(UV.x * 1.9, y * 0.55 - TIME * 0.42)).g;
	float s2 = texture(tex_noise, vec2(UV.x * 4.3 + 0.3, y * 0.9 - TIME * 0.66)).b;
	float streak = s1 * 0.6 + s2 * 0.5;
	float edge = smoothstep(0.0, 0.12, UV.x + (s1 - 0.5) * 0.12) * smoothstep(1.0, 0.88, UV.x - (s2 - 0.5) * 0.12);
	float white = smoothstep(0.35, 0.8, streak + UV.y * 0.22);
	ALBEDO = mix(vec3(0.17, 0.25, 0.25), vec3(0.86, 0.90, 0.92), white);
	ROUGHNESS = 0.35;
	ALPHA = edge * mix(0.72, 0.97, white) * smoothstep(0.0, 0.05, UV.y);
	EMISSION = ALBEDO * lamps(VERTEX, NORMAL, INV_VIEW_MATRIX);
}
