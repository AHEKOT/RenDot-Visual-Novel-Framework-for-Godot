shader_type canvas_item;
render_mode blend_disabled, unshaded;

uniform sampler2D back_buffer : hint_screen_texture, filter_nearest, repeat_disable;

#include "res://addons/rendot/presentation/visual_filters/effects.gdshaderinc"

void fragment() {
	COLOR = filter_pixel(back_buffer, SCREEN_UV, UV, SCREEN_PIXEL_SIZE);
}
