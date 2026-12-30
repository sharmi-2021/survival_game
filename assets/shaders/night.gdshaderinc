// Light from fires, the torch and the flashlight, and snow. These are worked out
// here and not with Godot lights: every real light would need a second graphics
// program per material, and compiling those freezes a browser.
global uniform vec4 lamp_a;       // xyz = place, w = reach in metres, 0 = off
global uniform vec4 lamp_b;
global uniform vec4 lamp_c;
global uniform vec4 beam_at;      // flashlight: xyz = place, w = strength
global uniform vec4 beam_to;      // xyz = direction
global uniform vec4 weather;      // x = lamps 0..1, y = wetness, z = snow

vec3 one_lamp(vec4 lamp, vec3 p, vec3 n) {
	vec3 d = lamp.xyz - p;
	float l = length(d);
	float a = min(0.72, max(0.0, 1.0 - l / max(lamp.w, 0.001)));
	return vec3(1.0, 0.50, 0.18) * a * a * (0.35 + 0.65 * max(dot(n, d / max(l, 0.01)), 0.0));
}

vec3 lamps(vec3 view_vertex, vec3 view_normal, mat4 to_world) {
	if (weather.x < 0.01) {
		return vec3(0.0);
	}
	vec3 p = (to_world * vec4(view_vertex, 1.0)).xyz;
	vec3 n = (to_world * vec4(view_normal, 0.0)).xyz;
	vec3 sum = (one_lamp(lamp_a, p, n) + one_lamp(lamp_b, p, n) + one_lamp(lamp_c, p, n)) * 5.0;
	if (beam_at.w > 0.0) {
		vec3 d = p - beam_at.xyz;
		float l = length(d);
		float cone = smoothstep(0.86, 0.975, dot(d / max(l, 0.01), beam_to.xyz));
		sum += vec3(1.0, 0.95, 0.82) * cone * beam_at.w * 7.0 * (0.35 + 0.65 * max(dot(n, -d / max(l, 0.01)), 0.0)) / (1.0 + l * l * 0.006) * smoothstep(60.0, 30.0, l);
	}
	return sum * weather.x;
}
