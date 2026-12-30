shader_type spatial;
render_mode cull_disabled;
// One shader for skin, clothes and gear, so only one program has to be prepared.
uniform float roughness = 0.9;
uniform float brightness = 1.0;

void fragment() {
	ALBEDO = COLOR.rgb * brightness;
	ROUGHNESS = roughness;
	SPECULAR = 0.4;
}
