shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec3 tint : source_color = vec3(1.0);

void fragment() {
	vec3 key = normalize(vec3(-0.4, 0.65, 0.8));
	ALBEDO = tint * (0.42 + 0.58 * max(dot(NORMAL, key), 0.0));
}
