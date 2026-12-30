shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
#include "res://assets/shaders/night.gdshaderinc"
// River and lake. Vertex colour: R = depth (0 shore .. 1 deep), G = flow speed.
uniform sampler2D tex_n : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;
uniform vec3 shallow : source_color = vec3(0.16, 0.20, 0.13);
uniform vec3 deep : source_color = vec3(0.020, 0.052, 0.046);
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz;
	vec2 a = texture(tex_n, uv * 0.16 + vec2(0.012, -0.11) * TIME).rg * 2.0 - 1.0;
	vec2 b = texture(tex_n, uv.yx * 0.071 + vec2(-0.045, 0.014) * TIME).rg * 2.0 - 1.0;
	float calm = 1.0 / (1.0 + length(VERTEX) * 0.035);
	vec2 r = (a + b) * mix(0.075, 0.24, COLOR.g) * calm;
	vec3 n = normalize(vec3(r.x, 1.0, r.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float d = COLOR.r;
	vec3 col = mix(shallow, deep, smoothstep(0.0, 0.75, d));
	float nz = texture(tex_noise, uv * vec2(0.35, 0.16) + vec2(0.0, -0.13) * TIME).g;
	float shore = smoothstep(0.16, 0.02, d) * smoothstep(0.35, 0.7, nz);
	float rapid = COLOR.g * smoothstep(0.56, 0.85, nz) * 0.8;
	float foam = clamp(shore * 0.45 + rapid, 0.0, 1.0);
	col = mix(col, vec3(0.30, 0.42, 0.48), weather.z * 0.7);   // thin ice
	ALBEDO = mix(col, vec3(0.75, 0.80, 0.80), foam);
	ROUGHNESS = mix(0.06, 0.8, foam);
	SPECULAR = 0.6;
	METALLIC = 0.0;
	ALPHA = clamp(mix(0.30, 0.90, smoothstep(0.0, 0.6, d)) + fres * 0.5 + foam * 0.5, 0.0, 1.0) * smoothstep(0.0, 0.03, d);
	EMISSION = ALBEDO * lamps(VERTEX, NORMAL, INV_VIEW_MATRIX);
}
