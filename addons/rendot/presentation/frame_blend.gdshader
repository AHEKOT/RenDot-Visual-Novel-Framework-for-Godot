shader_type canvas_item;
render_mode blend_premul_alpha;
#include "res://addons/rendot/presentation/transition_geometry.gdshaderinc"

uniform sampler2D previous_frame : source_color, filter_linear;
uniform vec2 previous_size = vec2(1.0);
uniform vec2 next_size = vec2(1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform int effect = 0;
uniform float pixel_steps = 5.0;
uniform vec2 pan = vec2(0.0);
uniform float additive : hint_range(0.0, 1.0) = 0.0;
varying vec4 tint;

vec4 premultiply(vec4 color) {
    return vec4(color.rgb * color.a, color.a);
}

void vertex() {
    tint = premultiply(COLOR);
}

void fragment() {
    vec2 extent = max(previous_size, next_size);
    vec2 uv = fract(UV + pan);
    vec4 coords = uv.xyxy;
    float weight = progress;
    if (effect == 1) {
        coords = frame_coords(uv, extent, progress);
    } else if (effect == 2) {
        float steps = 2.0 * pixel_steps;
        float index = min(floor(progress * steps), steps - 1.0);
        float block = exp2(min(24.0, min(index + 1.0, steps - index)));
        vec2 point = min(floor(uv * extent / block) * block + 0.5 * block, extent - 0.5) / extent;
        coords = point.xyxy;
        weight = step(0.5, progress);
    }
    vec2 old_uv = coords.xy * extent / previous_size;
    vec2 new_uv = coords.zw * extent / next_size;
    vec4 before = covers(old_uv, vec2(1.0)) ? premultiply(texture(previous_frame, old_uv)) : vec4(0.0);
    vec4 after = covers(new_uv, vec2(1.0)) ? premultiply(texture(TEXTURE, new_uv)) : vec4(0.0);
    COLOR = (effect == 1 ? over_frames(before, after) : mix(before, after, weight)) * tint;
    COLOR.a *= 1.0 - additive;
}
