shader_type spatial;
render_mode cull_disabled;
#include "res://assets/shaders/night.gdshaderinc"
// One shader for skin, clothes and gear, so only one program has to be prepared.
uniform float roughness = 0.9;
uniform float brightness = 1.0;
uniform vec3 tint = vec3(1.0);
uniform float glow = 0.0;           // shines by itself, for glow walls

void fragment() {
	ALBEDO = COLOR.rgb * brightness * tint;
	ROUGHNESS = roughness;
	SPECULAR = 0.4;
	EMISSION = ALBEDO * (lamps(VERTEX, NORMAL, INV_VIEW_MATRIX) + glow);
}
