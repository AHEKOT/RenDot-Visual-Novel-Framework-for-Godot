shader_type canvas_item;
uniform sampler2D silhouette : filter_linear, repeat_disable;
uniform vec4 bounds;
uniform vec2 offset;
varying vec2 body_uv;
void vertex() {
	VERTEX += offset;
	body_uv = (VERTEX - bounds.xy) / bounds.zw;
}
void fragment() {
	COLOR = vec4(.39, .188, .135, COLOR.a * texture(silhouette, body_uv).a);
}
