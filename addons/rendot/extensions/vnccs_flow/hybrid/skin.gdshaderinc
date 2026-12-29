// Kirie uses X right, Y away from the camera and Z up. All influences,
// rest positions and fabric modes share this coordinate space.
uniform sampler2D streams : filter_nearest, repeat_disable;
uniform vec4 rows[192];
uniform int first_vertex;
uniform sampler2D art : filter_linear_mipmap, repeat_disable;
uniform sampler2D detail : filter_linear_mipmap, repeat_disable;
varying vec3 N;
varying vec3 rest;

vec4 read4(int i) {
	return texelFetch(streams, ivec2(i % 2048, i / 2048), 0);
}

vec4 skin_row(ivec4 i, vec4 w, int r) {
	return rows[i.x + r] * w.x + rows[i.y + r] * w.y
		+ rows[i.z + r] * w.z + rows[i.w + r] * w.w;
}

vec3 skin(vec3 pos, vec3 n, vec4 joints, vec4 weights, out vec3 norm) {
	ivec4 i = ivec4(joints) * 3;
	vec4 a = skin_row(i, weights, 0);
	vec4 b = skin_row(i, weights, 1);
	vec4 c = skin_row(i, weights, 2);
	norm = normalize(vec3(dot(a.xyz, n), dot(b.xyz, n), dot(c.xyz, n)));
	vec4 v = vec4(pos, 1.0);
	return vec3(dot(a, v), dot(b, v), dot(c, v));
}

vec3 output_color(vec3 rgb) {
	if (OUTPUT_IS_SRGB) return rgb;
	return mix(rgb / 12.92, pow((rgb + .055) / 1.055, vec3(2.4)), step(vec3(.04045), rgb));
}
