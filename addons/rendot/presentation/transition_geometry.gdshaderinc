uniform vec4 crop_start = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 crop_end = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec2 offset_start = vec2(0.0);
uniform vec2 offset_end = vec2(0.0);
uniform vec2 push_direction = vec2(0.0);
uniform bool top_new = true;

bool covers(vec2 coord, vec2 extent) {
    return all(greaterThanEqual(coord, vec2(0.0))) && all(lessThan(coord, extent));
}

// First pair is the outgoing UV, second pair is the incoming UV.
// A clipped pixel is transparent, including when the source is a single actor.
vec4 frame_coords(vec2 uv, vec2 extent, float fraction) {
    if (fraction <= 0.0) return vec4(uv, -1.0, -1.0);
    if (fraction >= 1.0) return vec4(-1.0, -1.0, uv);
    if (push_direction != vec2(0.0)) {
        vec2 shift = round(push_direction * fraction * extent) / extent;
        return vec4(uv - shift, uv - shift + push_direction);
    }
    vec4 crop = round(mix(crop_start, crop_end, fraction) * extent.xyxy) / extent.xyxy;
    vec2 local = uv - round(mix(offset_start, offset_end, fraction) * extent) / extent;
    vec2 source = covers(local, crop.zw) ? local + crop.xy : vec2(-1.0);
    return top_new ? vec4(uv, source) : vec4(source, uv);
}

vec4 over_frames(vec4 outgoing, vec4 incoming) {
    return top_new ? incoming + outgoing * (1.0 - incoming.a) : outgoing + incoming * (1.0 - outgoing.a);
}
