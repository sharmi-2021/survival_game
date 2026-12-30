shader_type spatial;
#include "res://assets/shaders/night.gdshaderinc"
// Blends forest floor, grass, rock and wet sand.
// Vertex colour: R = grass amount, G = wetness near water, B = brightness.
uniform sampler2D tex_floor : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_floor_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_noise : filter_linear_mipmap, repeat_enable;

varying vec3 wpos;
varying vec3 wnormal;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = NORMAL;
	UV = wpos.xz;
	TANGENT = vec3(1.0, 0.0, 0.0);
	BINORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec3 n = normalize(wnormal);
	float far = smoothstep(25.0, 110.0, length(VERTEX)); // calm the detail in the distance
	vec3 big = texture(tex_noise, wpos.xz * 0.013).rgb;
	vec3 mid = texture(tex_noise, wpos.xz * 0.11).rgb;

	vec3 forest_floor = texture(tex_floor, wpos.xz * 0.38).rgb;
	forest_floor = mix(forest_floor, texture(tex_floor, wpos.zx * 0.11 + 0.37).rgb, 0.4);
	forest_floor = mix(vec3(dot(forest_floor, vec3(0.3, 0.6, 0.1))), forest_floor, 0.68) * vec3(0.80, 0.80, 0.76);
	forest_floor = mix(forest_floor, vec3(0.060, 0.070, 0.026), 0.45 * smoothstep(0.45, 0.75, big.b)); // moss
	vec3 grass = texture(tex_grass, wpos.xz * 0.30).rgb;
	grass = mix(grass, texture(tex_grass, wpos.zx * 0.083 + 0.21).rgb, 0.4) * mix(vec3(0.95, 0.9, 0.75), vec3(0.85, 1.1, 0.75), big.g);

	float g = smoothstep(0.38, 0.62, COLOR.r + (mid.r - 0.5) * 0.55);
	vec3 col = mix(forest_floor, grass, g);

	// shoreline: sand and gravel, darker where wet
	float wet = COLOR.g;
	vec3 sand = mix(vec3(0.20, 0.165, 0.115), vec3(0.34, 0.30, 0.225), mid.g) * (0.75 + 0.5 * mid.b);
	col = mix(col, sand, smoothstep(0.25, 0.6, wet + (mid.g - 0.5) * 0.35));
	col *= mix(1.0, 0.55, smoothstep(0.6, 1.0, wet));

	vec3 nm = texture(tex_floor_n, wpos.xz * 0.38).rgb;
	float rough = mix(0.95, 0.45, smoothstep(0.6, 1.0, wet));

	float rock = smoothstep(0.80, 0.66, n.y + (mid.r - 0.5) * 0.16);
	if (rock > 0.01) {
		vec3 w = pow(abs(n), vec3(4.0));
		w /= w.x + w.y + w.z;
		vec3 rc = texture(tex_rock, wpos.zy * 0.13).rgb * w.x + texture(tex_rock, wpos.xz * 0.13).rgb * w.y + texture(tex_rock, wpos.xy * 0.13).rgb * w.z;
		rc *= 0.75 + 0.5 * mid.b;
		rc = mix(rc, vec3(0.105, 0.115, 0.085) * (0.6 + 0.8 * big.g), far * 0.75);
		col = mix(col, rc, rock);
		nm = mix(nm, texture(tex_rock_n, w.x > w.z ? wpos.zy * 0.13 : wpos.xy * 0.13).rgb, rock);
		rough = mix(rough, 0.9, rock);
	}
	col *= COLOR.b * (0.8 + 0.4 * big.r) * (1.0 - 0.32 * weather.y);
	rough = mix(rough, 0.35, weather.y * 0.7);
	float snow = weather.z * smoothstep(0.62, 0.82, n.y + (mid.g - 0.5) * 0.25) * smoothstep(0.95, 0.5, wet) * (0.80 + 0.20 * smoothstep(0.3, 0.6, big.g + mid.b * 0.4));
	col = mix(col, vec3(0.74, 0.80, 0.88) * (0.86 + 0.2 * mid.r), snow);
	ALBEDO = col;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.0 - far;
	ROUGHNESS = rough;
	SPECULAR = 0.25;
	EMISSION = ALBEDO * lamps(VERTEX, NORMAL, INV_VIEW_MATRIX);
}
