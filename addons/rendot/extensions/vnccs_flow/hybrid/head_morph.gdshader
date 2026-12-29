shader_type canvas_item;

// The left three columns contain the art. The right three contain signed
// distances to silhouette, face, iris and line/shadow boundaries in texels.
// Art alpha stores a closed silhouette for thin, turning strands. The bottom
// strip holds nine square lookup tables addressed by the mesh UVs. RG holds
// the high bytes of each position in 1/128 texels. B holds the low X byte.
// Data in alpha uses the upper half-range to survive alpha edge padding.
uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform float border;
uniform vec2 angle;

varying vec4 modulation;
varying vec4 top_uv;
varying vec4 bottom_uv;
varying vec2 field_offset;
varying vec4 influence;
varying vec2 portrait;

#include "res://addons/rendot/extensions/vnccs_flow/hybrid/head_features.gdshaderinc"

vec2 anchor(ivec2 vertex, ivec2 cell, int side, int stride, vec2 size) {
	int index = cell.x + 3 * cell.y;
	vec4 code = texelFetch(atlas, vertex + ivec2(index * stride, 0), 0);
	code *= 255.0;
	code.a = 2.0 * (code.a - 128.0);
	vec2 local = (code.rg * 256.0 + code.ba) / 128.0;
	return (vec2(cell) * float(side) + local + border) / size;
}

void vertex() {
	modulation = COLOR;
	ivec2 size = textureSize(atlas, 0);
	ivec2 vertex = ivec2(UV * vec2(size));
	int side = (size.x - 2 * int(border)) / 6;
	int stride = size.y - 2 * int(border) - 3 * side;
	portrait = (vec2(vertex) - vec2(border, border + float(3 * side))) / float(stride - 1);
	vec2 key = clamp(angle + 1.0, vec2(0.0), vec2(2.0));
	ivec2 cell = min(ivec2(key), ivec2(1));
	vec2 t = key - vec2(cell);
	influence = vec4(1.0-t.x, t.x, 1.0-t.x, t.x) * vec4(1.0-t.y, 1.0-t.y, t.y, t.y);
	top_uv = vec4(anchor(vertex, cell, side, stride, vec2(size)),
				  anchor(vertex, cell + ivec2(1,0), side, stride, vec2(size)));
	bottom_uv = vec4(anchor(vertex, cell + ivec2(0,1), side, stride, vec2(size)),
					 anchor(vertex, cell + ivec2(1), side, stride, vec2(size)));
	top_uv = vec4(brow_uv(top_uv.xy, portrait), brow_uv(top_uv.zw, portrait));
	bottom_uv = vec4(brow_uv(bottom_uv.xy, portrait), brow_uv(bottom_uv.zw, portrait));
	field_offset = vec2(float(3*side) / float(size.x), 0.0);
}

vec4 decode_field(vec4 texel) {
	vec4 data = texel * 255.0;
	data.a = 2.0 * (data.a - 128.0);
	return (data - 128.0) * vec4(16.0, 10.0, 6.0, 12.0) / 127.0;
}

vec4 distances(vec2 uv) {
	return decode_field(texture(atlas, uv + field_offset));
}

// Reproject the nearest contour onto the interpolated surface. Sample only
// pigments of matching regions, so an occluded feature cannot shine through.
vec4 pigment(vec2 uv, vec4 field, vec4 target) {
	vec4 dx = dFdx(field);
	vec4 dy = dFdy(field);
	vec4 error = target - field;
	vec4 lock = 1.0 - smoothstep(vec4(0.3), vec4(3.0), abs(target));
	vec4 correction = clamp(error, vec4(-4.0), vec4(4.0)) * lock / (dx*dx + dy*dy + 0.18);
	vec2 offset = vec2(dot(correction,dx),dot(correction,dy)) / max(1.0, dot(lock,vec4(1.0)));
	vec2 coord = uv + dFdx(uv) * offset.x + dFdy(uv) * offset.y;
	vec4 actual = decode_field(textureGrad(atlas, coord + field_offset, dFdx(uv), dFdy(uv)));
	vec4 mismatch = 0.5 - 0.5 * clamp(actual * 1.4, -1.0, 1.0) * clamp(target * 1.4, -1.0, 1.0);
	float affinity = exp2(-dot(mismatch, vec4(9.0, 6.0, 3.0, 2.5)));
	vec3 tint = textureGrad(atlas, coord, dFdx(uv), dFdy(uv)).rgb;
	return vec4(tint * affinity, affinity);
}

void fragment() {
	vec4 a = distances(top_uv.xy);
	vec4 b = distances(top_uv.zw);
	vec4 c = distances(bottom_uv.xy);
	vec4 d = distances(bottom_uv.zw);
	vec4 surface = mat4(a,b,c,d) * influence;
	vec4 paint = mat4(pigment(top_uv.xy,a,surface), pigment(top_uv.zw,b,surface),
					  pigment(bottom_uv.xy,c,surface), pigment(bottom_uv.zw,d,surface)) * influence;
	float travel = 1.0 - dot(influence, influence);
	// Keep neighboring curls connected during a turn. At an authored pose
	// travel is zero, so the boundary agrees with the drawing exactly.
	vec4 hull = vec4(textureLod(atlas, top_uv.xy, 1.2).a, textureLod(atlas, top_uv.zw, 1.2).a,
					 textureLod(atlas, bottom_uv.xy, 1.2).a, textureLod(atlas, bottom_uv.zw, 1.2).a);
	float envelope = (dot(hull, influence) * 255.0 - 191.5) * (32.0 / 127.0);
	float coverage = surface.r + min(travel * 1.4, 0.82) * clamp(envelope - surface.r, 0.0, 3.0);
	float width = max(1.05, fwidth(coverage)) + 0.6 * travel;
	float edge = clamp(0.5 + (coverage + 0.45 * travel) / width, 0.0, 1.0);
	vec3 art = paint.rgb / max(paint.a, 0.0000001);
	if (animate_face && all(lessThan(abs(portrait - vec2(0.53, 0.54)), vec2(0.21, 0.16)))) {
		art = expression(art);
	}
	COLOR = modulation * vec4(art, edge);
}
