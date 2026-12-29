shader_type canvas_item;
render_mode blend_premul_alpha;

uniform vec2 pan = vec2(0.0);
uniform float additive : hint_range(0.0, 1.0) = 0.0;
varying vec4 tint;

void vertex() {
    tint = COLOR;
}

void fragment() {
    vec4 pixel = texture(TEXTURE, fract(UV + pan)) * tint;
    COLOR = vec4(pixel.rgb * pixel.a, pixel.a * (1.0 - additive));
}
