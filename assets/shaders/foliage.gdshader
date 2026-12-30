shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://assets/shaders/night.gdshaderinc"
// Leaves, needles, ferns and grass. Vertex colour: R sway, G occlusion, B phase.
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 translucency : source_color = vec3(0.30, 0.36, 0.10);
uniform float wind_strength = 0.16;
uniform float wind_speed = 1.3;
uniform float flutter = 0.035;
uniform float fade_start = 0.0; // metres; 0 keeps the plant at full size at any distance
uniform float fade_end = 0.0;
varying float shade;
varying vec3 hue;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (fade_end > 0.0) {
		float d = distance(origin, CAMERA_POSITION_WORLD);
		VERTEX *= 1.0 - smoothstep(fade_start, fade_end, d);
		VERTEX.y *= smoothstep(0.5, 2.4, d); // keep blades out of the lens
	}
	float t = TIME * wind_speed;
	float gust = 0.6 + 0.4 * sin(t * 0.31 + origin.x * 0.05 + origin.z * 0.03);
	vec2 sway = vec2(sin(t + wp.x * 0.23 + wp.z * 0.11), cos(t * 0.83 + wp.z * 0.21)) * wind_strength * gust;
	sway += vec2(sin(t * 4.7 + COLOR.b * 40.0 + wp.y * 2.0), cos(t * 5.3 + COLOR.b * 31.0)) * flutter * gust;
	VERTEX.xz += sway * COLOR.r;
	shade = COLOR.g;
	float id = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	hue = mix(vec3(0.82, 0.88, 0.78), vec3(1.16, 1.07, 0.86), id) * (0.88 + 0.24 * COLOR.b);
}

void fragment() {
	vec4 c = texture(tex, UV);
	vec2 dx = dFdx(UV) * 512.0;
	vec2 dy = dFdy(UV) * 512.0;
	float mip = max(0.0, 0.5 * log2(max(dot(dx, dx), dot(dy, dy))));
	ALPHA = c.a * (1.0 + mip * 0.28); // keeps far leaves from thinning out
	ALPHA_SCISSOR_THRESHOLD = 0.42;
	ALBEDO = mix(c.rgb * tint * hue, vec3(0.66, 0.72, 0.80), weather.z * 0.62) * shade;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = 0.9;
	BACKLIGHT = translucency * c.rgb * 2.2 * shade;
	EMISSION = ALBEDO * lamps(VERTEX, NORMAL, INV_VIEW_MATRIX);
}
