shader_type spatial;
#include "res://assets/shaders/night.gdshaderinc"
// World-space triplanar rock with moss on upward faces, so no UVs are needed.
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_moss : source_color, filter_linear_mipmap, repeat_enable;
uniform float scale = 0.36;
uniform float moss = 0.8;
varying vec3 wpos;
varying vec3 wn;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 w = pow(abs(wn), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 p = wpos * scale;
	vec3 c = texture(tex, p.zy).rgb * w.x + texture(tex, p.xz).rgb * w.y + texture(tex, p.xy).rgb * w.z;
	float m = smoothstep(0.55, 0.9, wn.y + (c.r - 0.3) * 1.2) * moss;
	c = mix(c * 1.05, texture(tex_moss, wpos.xz * 0.6).rgb * 0.9, m);
	c = mix(c, vec3(0.74, 0.80, 0.88), weather.z * smoothstep(0.45, 0.8, wn.y));
	ALBEDO = c * COLOR.g;
	ROUGHNESS = mix(0.8, 0.95, m);
	SPECULAR = 0.3;
	EMISSION = ALBEDO * lamps(VERTEX, NORMAL, INV_VIEW_MATRIX);
}
