// HeadFeatures is registered to the same nine tiles as the portrait. Each
// view has four scanlines indexed by source X: lids, iris, lips, skin.
// Interpolate the coordinate frames first, then draw each moving part once.
uniform sampler2D features : filter_linear_mipmap, repeat_disable;
uniform bool animate_face = false;
uniform vec2 gaze;
uniform vec3 brow_r;
uniform vec3 brow_l;
uniform float cheek;
uniform vec4 lids; // Right/left openness, right/left smile
uniform vec2 mouth; // Form, opening

vec4 feature(vec2 point) {
	return textureLod(features, (point + border) / vec2(textureSize(features, 0)), 0.0);
}

vec3 frame_at(vec2 uv) {
	vec2 pos = uv * vec2(textureSize(atlas, 0)) - border;
	float side = (float(textureSize(atlas, 0).x) - 2.0 * border) / 6.0;
	vec2 cell = floor(pos / side);
	vec2 local = pos - cell * side - 4.0;
	return vec3(local.x, dot(cell, vec2(4.0, 12.0)) + 0.5, local.y - (150.0 + cell.y * 45.0));
}

// Displace each view's brow between the pinned lash line and hairline.
// The falloff also pins the bridge separating the two eyebrows.
vec2 brow_uv(vec2 uv, vec2 grid) {
	vec3 brow = grid.x < 0.53 ? brow_r : brow_l;
	if (brow == vec3(0.0) || abs(grid.y - 0.445) > 0.08) { return uv; }
	vec3 frame = frame_at(uv);
	float dist = feature(frame.xy).y * 64.0 - 12.0 - frame.z;
	float u = (abs(grid.x - 0.535) - 0.09) / 0.08;
	float weight = (1.0 - smoothstep(0.72, 1.1, abs(u))) * (1.0 - smoothstep(19.0, 34.0, dist));
	float shift = dot(brow, vec3(7.0, -6.0 * u, 3.0 * (1.0 - u*u)));
	float falloff = clamp((dist - 5.0) / 11.0, 0.0, 1.0);
	uv.y += falloff * weight * clamp(shift, -3.8, 6.7) / float(textureSize(atlas, 0).y);
	return uv;
}

mat4 eye_at(vec3 frame) {
	vec4 curve = feature(frame.xy);
	vec4 iris = feature(frame.xy + vec2(0.0, 1.0));
	vec4 skin = feature(frame.xy + vec2(0.0, 3.0));
	float y = frame.z + 12.0;
	// Keep the two domains separate even where registration crosses the bridge.
	float side = portrait.x < 0.53 ? 0.25 : 1.0;
	curve.x += (iris.a - side) * 1.4;
	return mat4(vec4((curve.x - 0.5) * 4.0, y - curve.y * 64.0, curve.z * 20.0, (skin.a - 0.5) * 40.0),
				vec4((iris.x - 0.5) * 10.0, (y - iris.y * 64.0) / (iris.z * 12.0), (curve.a - 0.25) * 10.0, 0.0),
				skin, vec4(0.0));
}

vec3 eye_color(vec3 art, mat4 eye, float openness, float smile) {
	float u = eye[0].x;
	float y = eye[0].y;
	float height = eye[0].z;
	float span = 1.0 - u * u;
	float outer = portrait.x < 0.53 ? -u : u;
	if (span < -1.0 || y < -10.0 || y > height + 8.0) { return art; }

	float blink = 1.0 - openness;
	float curve = max(span, 0.0);
	float shut = eye[0].w + curve * (4.6 - 8.0 * smile) + 0.95 - max(outer, 0.0);
	float upper = blink * shut;
	float lower = upper + height * openness * (1.0 - 0.32 * smile);
	float thickness = mix(eye[1].z, (1.8 + 1.2 * outer) * (0.78 + 0.7 * sqrt(curve)), blink);
	float sides = smoothstep(-0.06, 0.09, span);
	float aperture = smoothstep(-0.85, 0.85, min(y - upper, lower - y)) * sides * smoothstep(0.0, 0.08, openness);
	vec2 p = eye[1].xy - gaze * vec2(1.0, 0.55);
	vec2 iris_uv = (vec2(101.5, 141.5) + border + clamp(p, vec2(-1.08), vec2(1.08)) * 91.0);
	vec4 iris = textureLod(features, iris_uv / vec2(textureSize(features, 0)), 3.0);
	iris.a *= 1.0 - smoothstep(1.0, 1.07, length(p));
	vec3 white = mix(vec3(0.62, 0.56, 0.58), vec3(0.985, 0.98, 0.98), smoothstep(0.0, 4.0, y - upper));
	vec3 globe = mix(white, iris.rgb, iris.a);
	float travel = max(length(gaze), blink + smile);
	vec3 color = mix(art, globe, aperture * smoothstep(0.0, 0.12, travel));
	// The skin moves over the old eyelashes as both lids close.
	float cover = smoothstep(-eye[1].z - 3.6, -eye[1].z - 0.7, y)
				* (1.0 - smoothstep(height + 2.8, height + 7.0, y));
	cover *= smoothstep(-0.36, -0.02, span + 0.35 * smoothstep(0.9, 1.2, outer));
	vec3 skin = eye[2].rgb * (1.0 - 0.085 * smoothstep(0.0, 13.0, upper - y));
	vec3 ink = vec3(0.055, 0.029, 0.058);
	vec3 moving = mix(skin, globe, aperture);
	float rim = sides * openness * (1.0 - smoothstep(0.0, 0.94, abs(y - lower)));
	moving = mix(moving, ink, 0.6 * rim);
	float wing = smoothstep(0.78, 1.22, outer);
	float edge = upper - 3.6 * wing;
	float lash = smoothstep(-0.92, 0.92, min(edge - y, y - edge + thickness * (1.0 - wing)));
	lash *= smoothstep(-0.31, 0.08, span + 0.24 * wing);
	moving = mix(moving, ink, lash);
	return mix(color, moving, max(cover, lash) * smoothstep(0.0, 0.09, blink + smile));
}

vec3 lips_at(vec3 frame) {
	vec4 data = feature(frame.xy + vec2(0.0, 2.0));
	return vec3((data.x - 0.5) * 6.0, frame.z - 35.0 - data.y * 64.0, data.z * 5.0);
}

vec3 lip_color(vec3 art, vec3 lip) {
	float form = mouth.x;
	float opening = mouth.y;
	float smile = max(form, 0.0);
	float u = lip.x / (1.0 + 0.68 * smile + 0.26 * opening + 0.18 * abs(form));
	float span = 1.0 - u * u;
	float y = lip.y;
	if (abs(u) > 1.16 || abs(y) > 17.0) { return art; }
	float curve = mix(lip.z, 0.7, opening);
	float line = curve * u * u + form * (1.35 - 3.9 * u * u) - smile * curve * u * u;
	float upper = line - opening * 3.5 * max(span, 0.0);
	float lower = line + opening * 10.0 * pow(max(span, 0.0), 0.72);
	float v = (y - upper) / max(lower - upper, 0.1);
	vec3 inside = feature(vec2(250.0 + u * 31.0, 52.0 + clamp(v, 0.0, 1.0) * 54.0)).rgb;
	vec4 tongue = feature(vec2(354.0, 100.0) + clamp(vec2(u, v - 1.12), vec2(-0.5), vec2(0.5)) * vec2(115.0, 118.0));
	inside = mix(inside, tongue.rgb, tongue.a);
	float teeth = smoothstep(0.0, 1.0, 0.22 * (lower - upper) - (y - upper));
	inside = mix(inside, feature(vec2(310.0 + u * 81.0, 179.0 + clamp(v, 0.0, 0.22) * 120.0)).rgb, teeth);
	float cavity = min(y - upper, lower - y);
	float end = smoothstep(-0.11, 0.06, span);
	float outline = 1.0 - smoothstep(0.0, 1.23, abs(cavity));
	float erase = (1.0 - smoothstep(1.4, 2.9, abs(y - lip.z * lip.x * lip.x))) * (1.0 - smoothstep(1.0, 1.24, abs(lip.x)));
	vec3 skin = vec3(0.99, 0.813, 0.748);
	vec3 color = mix(art, skin, erase);
	color = mix(color, inside, end * smoothstep(-0.4, 0.4, cavity));
	color = mix(color, vec3(0.24, 0.118, 0.104), end * outline);
	return mix(art, color, smoothstep(0.0, 0.09, abs(form) + opening * 3.0));
}

vec3 expression(vec3 art) {
	if (cheek > 0.0) {
		vec2 delta = vec2(abs(portrait.x - 0.535) - 0.102, portrait.y - 0.556) / vec2(0.067, 0.037);
		float flush = cheek * (1.0 - smoothstep(0.0, 1.0, length(delta))) * smoothstep(0.72, 0.98, art.r);
		art *= vec3(1.0, 1.0 - 0.21 * flush, 1.0 - 0.14 * flush);
	}
	vec3 a = frame_at(top_uv.xy);
	vec3 b = frame_at(top_uv.zw);
	vec3 c = frame_at(bottom_uv.xy);
	vec3 d = frame_at(bottom_uv.zw);
	if (portrait.y > 0.56) {
		if (mouth == vec2(0.0)) { return art; }
		vec3 lips = lips_at(a) * influence.x + lips_at(b) * influence.y +
					lips_at(c) * influence.z + lips_at(d) * influence.w;
		return lip_color(art, lips);
	}
	vec2 lid = portrait.x < 0.53 ? lids.xz : lids.yw;
	if (gaze == vec2(0.0) && lid == vec2(1.0, 0.0)) { return art; }
	mat4 eye = eye_at(a) * influence.x + eye_at(b) * influence.y +
			   eye_at(c) * influence.z + eye_at(d) * influence.w;
	return eye_color(art, eye, lid.x, lid.y);
}
