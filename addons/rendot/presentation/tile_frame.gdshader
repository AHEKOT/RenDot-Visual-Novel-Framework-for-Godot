shader_type canvas_item;
render_mode blend_premul_alpha;
uniform vec2 cell_size = vec2(1.0);
varying vec4 canvas_tint;

void vertex() {
	canvas_tint = COLOR;
}

void fragment() {
	vec2 extent = vec2(textureSize(TEXTURE, 0));
	vec2 pixel = fract(UV * extent / cell_size) * cell_size;
	vec2 uv = clamp(pixel, vec2(0.5), cell_size - vec2(0.5)) / extent;
	COLOR = texture(TEXTURE, uv) * vec4(canvas_tint.rgb * canvas_tint.a, canvas_tint.a);
}
