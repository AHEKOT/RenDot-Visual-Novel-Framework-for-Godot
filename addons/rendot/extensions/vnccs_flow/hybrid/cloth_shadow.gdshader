shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_draw_never;
#include "cloth.gdshaderinc"
uniform sampler2D surface_depth : hint_depth_texture, filter_nearest, repeat_disable;
void fragment() {
	if (texture(surface_depth, SCREEN_UV).r <= 0.0) discard;
	if (texture(art, UV).a < .4 && side.w < .5) discard;
	ALBEDO = output_color(vec3(.135,.057,.042));
	ALPHA = .29;
}
