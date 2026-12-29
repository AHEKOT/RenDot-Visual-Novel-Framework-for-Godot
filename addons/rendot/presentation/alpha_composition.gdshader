shader_type canvas_item;
render_mode blend_premul_alpha;

// Transparent Godot viewports already contain premultiplied colors.
uniform sampler2D mask_frame : filter_linear;
uniform sampler2D next_frame : filter_linear;
uniform bool use_mask = false;
uniform bool invert = false;
uniform bool blend_frames = false;
uniform bool opaque = false;
varying vec4 tint;

void vertex() {
	tint = vec4(COLOR.rgb * COLOR.a, COLOR.a);
}

void fragment() {
	vec4 result = texture(TEXTURE, UV);
	if (use_mask) {
		float coverage = texture(mask_frame, UV).a;
		if (invert) coverage = 1.0 - coverage;
		if (blend_frames) {
			result = mix(result, texture(next_frame, UV), coverage);
			if (opaque) result.a = 1.0;
		} else {
			result *= coverage;
		}
	}
	COLOR = result * tint;
}
