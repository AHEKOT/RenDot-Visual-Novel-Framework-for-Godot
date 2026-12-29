shader_type canvas_item;

// The two halves come from the same decoder and always have the same clock.
varying vec4 tint;

void vertex() {
    tint = COLOR;
}

void fragment() {
    float inset = 0.5 * TEXTURE_PIXEL_SIZE.x;
    vec2 uv = vec2(clamp(0.5 * UV.x, inset, 0.5 - inset), UV.y);
    vec3 rgb = texture(TEXTURE, uv).rgb;
    float opacity = texture(TEXTURE, uv + vec2(0.5, 0.0)).r;
    COLOR = vec4(rgb, opacity) * tint;
}

