shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

// The headless shader compiler cannot forward the built-in TEXTURE to helpers.
uniform sampler2D source_texture : source_color, repeat_disable;

#include "res://addons/rendot/presentation/visual_filters/effects.gdshaderinc"

void fragment() {
	COLOR = filter_pixel(source_texture, UV, UV, TEXTURE_PIXEL_SIZE);
}
