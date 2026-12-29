shader_type canvas_item;
render_mode blend_premul_alpha;
uniform bool filter_world = false;
uniform vec2 source_extent = vec2(0.0);
varying vec4 canvas_tint;
void vertex() {
    canvas_tint = COLOR;
}
void fragment() {
    // Viewport pixels already contain premultiplied RGB; tint opacity must too.
    vec2 sample_uv = UV;
    // A native render target may be larger than its one-pixel logical child.
    if (source_extent.x > 0.0 && source_extent.y > 0.0) {
        // NinePatchRect's pixel size describes its region, not the full target.
        vec2 pixel_size = 1.0 / vec2(textureSize(TEXTURE, 0));
        sample_uv = clamp(sample_uv, pixel_size * 0.5, (source_extent - 0.5) * pixel_size);
    }
    vec4 frame;
    // A live 3D render target has no mip chain. When more than two
    // texels span a window pixel, sample all four quadrants of its area.
    vec2 footprint = fwidth(UV);
    if (filter_world && any(greaterThan(footprint, TEXTURE_PIXEL_SIZE * 2.001))) {
        vec2 a = 0.25 * footprint;
        vec2 b = vec2(a.x, -a.y);
        frame = 0.25 * (texture(TEXTURE, sample_uv - a) + texture(TEXTURE, sample_uv + a)
                      + texture(TEXTURE, sample_uv - b) + texture(TEXTURE, sample_uv + b));
    } else {
        frame = texture(TEXTURE, sample_uv);
    }
    COLOR = frame * vec4(canvas_tint.rgb * canvas_tint.a, canvas_tint.a);
}
