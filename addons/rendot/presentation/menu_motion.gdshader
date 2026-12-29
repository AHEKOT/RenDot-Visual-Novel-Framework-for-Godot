shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://addons/rendot/presentation/transition_geometry.gdshaderinc"
#include "res://addons/rendot/presentation/swing.gdshaderinc"
uniform bool is_swing = false;

uniform sampler2D live_frame : hint_screen_texture, repeat_disable, filter_nearest;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec2 canvas_size;
uniform vec2 axis_x;
uniform vec2 axis_y;

void fragment() {
    vec4 coords = frame_coords(UV, canvas_size, progress);
    vec2 old_uv = SCREEN_UV + (coords.x - UV.x) * axis_x + (coords.y - UV.y) * axis_y;
    vec2 new_uv = SCREEN_UV + (coords.z - UV.x) * axis_x + (coords.w - UV.y) * axis_y;
    vec4 outgoing = covers(coords.xy, vec2(1.0)) ? texture(TEXTURE, old_uv) : vec4(0.0);
    vec4 incoming = covers(coords.zw, vec2(1.0)) ? texture(live_frame, new_uv) : vec4(0.0);
    COLOR = over_frames(outgoing, incoming);
    if (is_swing) {
        vec2 coord = swing_coords(UV, progress);
        vec2 src = SCREEN_UV + (coord.x - UV.x) * axis_x + (coord.y - UV.y) * axis_y;
        vec4 face = vec4(0.0);
        if (covers(coord, vec2(1.0))) {
            face = progress < 0.5 ? texture(TEXTURE, src) : texture(live_frame, src);
        }
        COLOR = swing_over(face, UV);
    }
}
