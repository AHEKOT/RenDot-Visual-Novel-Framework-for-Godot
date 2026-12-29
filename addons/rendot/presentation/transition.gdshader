shader_type canvas_item;
render_mode blend_premul_alpha;
#include "res://addons/rendot/presentation/transition_geometry.gdshaderinc"
#include "res://addons/rendot/presentation/swing.gdshaderinc"
uniform sampler2D next_frame : filter_linear;
uniform sampler2D mask_frame : filter_linear;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform int effect = 0;
uniform float pixel_steps = 5.0;
uniform vec2 direction = vec2(1.0, 0.0);
uniform bool reverse_mask = false;
uniform float mask_ramp = 8.0;
varying vec4 canvas_tint;
void vertex() {
    canvas_tint = COLOR;
}
void fragment() {
    vec2 uv = UV;
    vec4 before = texture(TEXTURE, uv);
    vec4 after = texture(next_frame, uv);
    float blend = progress;
    if (effect == 1) {
        float edge = direction.x != 0.0 ? uv.x : uv.y;
        if (direction.x + direction.y < 0.0) edge = 1.0 - edge;
        blend = step(edge, progress);
    } else if (effect == 2) {
        float radius = max(abs(uv.x - 0.5), abs(uv.y - 0.5)) * 2.0;
        blend = reverse_mask ? 1.0 - step(radius, 1.0-progress) : step(radius, progress);
    } else if (effect == 3) {
        blend = step(fract(uv.x * 16.0), progress);
    } else if (effect == 4) {
        vec2 cell = abs(fract(uv * vec2(16.0, 9.0)) - 0.5) * 2.0;
        blend = step(max(cell.x, cell.y), progress);
    } else if (effect == 5 && progress < 1.0) {
        float steps = 2.0 * pixel_steps;
        float step_index = min(floor(progress * steps), steps - 1.0);
        float block = exp2(min(24.0, min(step_index + 1.0, steps - step_index)));
        vec2 size = vec2(textureSize(TEXTURE, 0));
        vec2 point = min(floor(uv * size / block) * block + 0.5 * block, size - 0.5) / size;
        before = texture(TEXTURE, point);
        after = texture(next_frame, point);
        blend = step(0.5, progress);
    } else if (effect == 6) {
        float mask = texture(mask_frame, uv).r;
        if (reverse_mask) mask = 1.0 - mask;
        // The source ramp starts at white and spans ramplen shades per 256 levels.
        float ramp = max(mask_ramp, 1.0);
        blend = clamp((mask - 1.0 + progress * (1.0 + ramp / 256.0)) * 256.0 / ramp, 0.0, 1.0);
    } else if (effect == 7) {
        blend = texture(mask_frame, uv).a;
        if (reverse_mask) blend = 1.0 - blend;
    } else if (effect == 8) {
        vec4 coords = frame_coords(uv, vec2(textureSize(TEXTURE, 0)), progress);
        vec4 outgoing = covers(coords.xy, vec2(1.0)) ? texture(TEXTURE, coords.xy) : vec4(0.0);
        vec4 incoming = covers(coords.zw, vec2(1.0)) ? texture(next_frame, coords.zw) : vec4(0.0);
        before = over_frames(outgoing, incoming);
        after = before;
    } else if (effect == 9) {
        vec2 coord = swing_coords(uv, progress);
        vec4 face = vec4(0.0);
        if (covers(coord, vec2(1.0))) {
            face = progress < 0.5 ? texture(TEXTURE, coord) : texture(next_frame, coord);
        }
        before = swing_over(face, uv);
        after = before;
    }
    if (progress <= 0.0) blend = 0.0;
    if (progress >= 1.0) blend = 1.0;
    COLOR = mix(before, after, blend) * vec4(canvas_tint.rgb * canvas_tint.a, canvas_tint.a);
}
