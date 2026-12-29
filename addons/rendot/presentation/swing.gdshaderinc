uniform bool swing_vertical = false;
uniform bool swing_reverse = false;
uniform float swing_aspect = 1.0;
uniform vec2 swing_extent = vec2(1.0);
uniform vec4 swing_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform bool swing_has_backdrop = false;
uniform sampler2D swing_backdrop : repeat_disable, filter_linear;

// Intersect a camera ray with a plane turning about its center. The incoming
// side starts at -90 degrees so its lettering is never mirrored.
vec2 swing_coords(vec2 uv, float t) {
    float angle = (t < 0.5 ? t : t - 1.0) * PI * (swing_reverse ? -1.0 : 1.0);
    float c = cos(angle);
    vec2 p = uv - vec2(0.5);
    float depth = swing_vertical ? -p.y * swing_aspect : p.x;
    float divisor = c - depth * sin(angle) * 1.534654; // 2 tan(75 degrees / 2).
    if (c < 0.00001 || divisor <= 0.0) return vec2(-1.0);
    p *= swing_vertical ? vec2(c, 1.0) : vec2(1.0, c);
    return p / divisor / swing_extent + vec2(0.5);
}

vec4 swing_over(vec4 frame, vec2 uv) {
    vec4 back = swing_has_backdrop ? texture(swing_backdrop, uv) : vec4(swing_color.rgb * swing_color.a, swing_color.a);
    return frame + back * (1.0 - frame.a);
}
