uniform sampler2D mask_texture : filter_linear, repeat_disable;
uniform vec4 bounds;
uniform bool inverted;
varying vec2 mask_uv;

void vertex() {
	mask_uv = (VERTEX - bounds.xy) / bounds.zw;
}

void fragment() {
	float coverage = texture(mask_texture, mask_uv).a;
	COLOR.a *= inverted ? 1.0 - coverage : coverage;
#ifdef MULTIPLY
	COLOR = vec4(mix(vec3(1.0), COLOR.rgb, COLOR.a), 1.0);
#endif
}
