shader_type spatial;
#include "res://assets/shaders/night.gdshaderinc"
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float wind_strength = 0.16;
uniform float wind_speed = 1.3;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wind_speed;
	float gust = 0.6 + 0.4 * sin(t * 0.31 + origin.x * 0.05 + origin.z * 0.03);
	VERTEX.xz += vec2(sin(t + wp.x * 0.23 + wp.z * 0.11), cos(t * 0.83 + wp.z * 0.21)) * wind_strength * gust * COLOR.r;
}

void fragment() {
	ALBEDO = texture(tex, UV).rgb * tint * COLOR.g;
	NORMAL_MAP = texture(tex_n, UV).rgb;
	NORMAL_MAP_DEPTH = 1.3;
	ROUGHNESS = 0.95;
	SPECULAR = 0.15;
	EMISSION = ALBEDO * lamps(VERTEX, NORMAL, INV_VIEW_MATRIX);
}
