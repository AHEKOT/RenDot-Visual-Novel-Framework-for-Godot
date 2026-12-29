// Image-processing references for the Godot implementations:
// https://imagemagick.org/command-line-options/#ordered-dither
// https://docs.krita.org/en/reference_manual/filters/map.html#gradient-map
// https://helpx.adobe.com/photoshop/desktop/effects-filters/blur-sharpen-filters/filter-effects-reference.html
// https://github.com/BradLarson/GPUImage2
// https://gmic.eu/reference/list_of_commands.html
// https://docs.libretro.com/shader/crt/
// https://github.com/libretro/slang-shaders/tree/master/vhs
const int LAST_BASIC_EFFECT = 24;
const int LAST_COLOR_RASTER = 40;
const int LAST_DRAWING_LIGHT = 61;
uniform int effect;
uniform float strength;
uniform vec3 settings;
uniform vec3 extra_settings;
uniform sampler2D texture_a : filter_linear, repeat_disable;
uniform bool has_texture_a;
uniform sampler2D history_texture : filter_linear, repeat_disable;
uniform bool has_history;
uniform vec4 dark : source_color;
uniform vec4 light : source_color;
uniform vec4 middle_dark : source_color;
uniform vec4 middle_light : source_color;

float luminance(vec3 color) {
	return dot(color, vec3(0.2126, 0.7152, 0.0722));
}

vec3 straight_rgb(vec4 premultiplied) {
	return premultiplied.rgb / max(premultiplied.a, 0.00001);
}

float hash_pixel(vec2 p) {
	vec3 q = fract(p.xyx * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float bayer2(ivec2 cell) {
	return float(((cell.x ^ cell.y) << 1) | cell.y);
}

float ordered_threshold(vec2 pixel, int pattern) {
	ivec2 cell = ivec2(mod(pixel, 8.0));
	float first = bayer2(cell % 2);
	if (pattern == 0) {
		return (first + 0.5) / 4.0;
	}
	float second = bayer2((cell / 2) % 2);
	if (pattern == 1) {
		return (4.0 * first + second + 0.5) / 16.0;
	}
	if (pattern == 2) {
		return (16.0 * first + 4.0 * second + bayer2(cell / 4) + 0.5) / 64.0;
	}
	return 0.25 + 0.5 * float((cell.x + cell.y) % 2);
}

vec2 rotate_sample(vec2 p, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return mat2(vec2(c, s), vec2(-s, c)) * p;
}

float halftone_mark(float ink, float spacing, vec2 grid, int pattern) {
	vec2 cell = abs(fract(grid) - 0.5);
	float radius = sqrt(clamp(ink, 0.0, 1.0)) * 0.7071;
	float distance_to_center = length(cell);
	if (pattern == 1) {
		distance_to_center = cell.y;
		radius = ink * 0.5;
	} else if (pattern == 2) {
		distance_to_center = cell.x + cell.y;
	}
	float edge = 0.35 / spacing;
	return (1.0 - smoothstep(radius - edge, radius + edge, distance_to_center)) * step(0.001, ink);
}

float halftone_plate(sampler2D source, vec2 pixel, vec2 texel, float spacing, float angle, int plate) {
	vec2 grid = rotate_sample(pixel, angle) / spacing;
	vec2 center = rotate_sample((floor(grid) + 0.5) * spacing, -angle);
	vec3 sample_color = straight_rgb(texture(source, center * texel));
	float black = 1.0 - max(max(sample_color.r, sample_color.g), sample_color.b);
	float ink = black;
	if (plate < 3) {
		ink = (1.0 - sample_color[plate] - black) / max(1.0 - black, 0.00001);
	}
	return halftone_mark(ink, spacing, grid, 0);
}

#include "res://addons/rendot/presentation/visual_filters/color_raster.gdshaderinc"
#include "res://addons/rendot/presentation/visual_filters/drawing_light.gdshaderinc"
#include "res://addons/rendot/presentation/visual_filters/video_warp.gdshaderinc"

vec4 filter_pixel(sampler2D source, vec2 uv, vec2 region_uv, vec2 texel) {
	vec4 original = texture(source, uv);
	if (effect > LAST_BASIC_EFFECT) {
		vec4 filtered;
		if (effect <= LAST_COLOR_RASTER) {
			filtered = color_raster_pixel(source, uv, region_uv, texel, original);
		} else if (effect <= LAST_DRAWING_LIGHT) {
			filtered = drawing_light_pixel(source, uv, region_uv, texel, original);
		} else {
			filtered = video_warp_pixel(source, uv, region_uv, texel, original);
		}
		return mix(original, filtered, strength);
	}
	vec3 color = straight_rgb(original);
	float value = luminance(color);
	vec2 pixel = uv / texel;
	float a = settings.x;
	float b = settings.y;
	float c = settings.z;
	float alpha = original.a;
	if (effect == 1) {
		vec4 sample_pixel = texture(source, (floor(pixel / a) * a + vec2(floor(a * 0.5) + 0.5)) * texel);
		color = straight_rgb(sample_pixel);
		alpha = sample_pixel.a;
	} else if (effect == 2 || effect == 3) {
		float offset = effect == 2 ? ordered_threshold(floor(pixel / b), int(c)) : 0.5;
		float levels = a - 1.0;
		color = floor(color * levels + offset) / levels;
	} else if (effect == 4) {
		color = vec3(step(a, value));
	} else if (effect == 5) {
		color = vec3(value);
	} else if (effect == 6) {
		color = vec3(dot(color, vec3(0.393, 0.769, 0.189)),
			dot(color, vec3(0.349, 0.686, 0.168)), dot(color, vec3(0.272, 0.534, 0.131)));
	} else if (effect == 7) {
		color = vec3(1.0) - color;
	} else if (effect == 8) {
		color = mix(dark.rgb, light.rgb, value);
	} else if (effect == 9) {
		color = (color - 0.5) * b + 0.5 + a;
	} else if (effect == 10) {
		vec3 axis = normalize(vec3(1.0));
		float angle = radians(a);
		color = color * cos(angle) + cross(axis, color) * sin(angle) + axis * dot(axis, color) * (1.0 - cos(angle));
		color = mix(vec3(luminance(color)), color, b);
	} else if (effect == 11) {
		float angle = radians(b);
		if (int(c) == 3) {
			vec3 ink = vec3(halftone_plate(source, pixel, texel, a, angle, 0),
				halftone_plate(source, pixel, texel, a, angle + PI / 3.0, 1),
				halftone_plate(source, pixel, texel, a, angle - PI / 12.0, 2));
			float black = halftone_plate(source, pixel, texel, a, angle + PI / 6.0, 3);
			color = mix(light.rgb * (1.0 - ink), dark.rgb, black);
		} else {
			vec2 grid = rotate_sample(pixel, angle) / a;
			vec2 center = rotate_sample((floor(grid) + 0.5) * a, -angle);
			float ink = 1.0 - luminance(straight_rgb(texture(source, center * texel)));
			color = mix(light.rgb, dark.rgb, halftone_mark(ink, a, grid, int(c)));
		}
	} else if (effect == 12) {
		float frame = floor(TIME * c);
		float grain = hash_pixel(floor(pixel / a) + frame * vec2(17.0, 47.0)) - 0.5;
		color += grain * b;
	} else if (effect == 13) {
		float row = 0.5 - 0.5 * cos(6.2831853 * pixel.y / a);
		color *= 1.0 - row * b;
	} else if (effect == 14) {
		vec2 dx = vec2(a * texel.x, 0.0);
		color.r = straight_rgb(texture(source, uv + dx)).r;
		color.b = straight_rgb(texture(source, uv - dx)).b;
	} else if (effect == 15) {
		float edge = smoothstep(a, a + b, length(2.0 * region_uv - 1.0));
		color = mix(color, dark.rgb, edge);
	} else if (effect == 16) {
		vec2 offset = vec2(sin(pixel.y / b * 6.2831853 + TIME * c) * a * texel.x, 0.0);
		vec4 warped = texture(source, uv + offset);
		color = straight_rgb(warped);
		alpha = warped.a;
	} else if (effect == 17) {
		float neighbor = 0.0;
		for (int i = 0; i < 8; i++) {
			float angle = float(i) * 0.78539816;
			vec2 offset = a * vec2(cos(angle), sin(angle)) * texel;
			neighbor = max(neighbor, texture(source, uv + offset).a);
		}
		float border = neighbor * (1.0 - alpha);
		alpha += border;
		color = (original.rgb + dark.rgb * border) / max(alpha, 0.00001);
	} else if (effect == 18) {
		float tl = luminance(texture(source, uv + vec2(-1, -1) * texel).rgb);
		float tc = luminance(texture(source, uv + vec2(0, -1) * texel).rgb);
		float tr = luminance(texture(source, uv + vec2(1, -1) * texel).rgb);
		float ml = luminance(texture(source, uv + vec2(-1, 0) * texel).rgb);
		float mr = luminance(texture(source, uv + vec2(1, 0) * texel).rgb);
		float bl = luminance(texture(source, uv + vec2(-1, 1) * texel).rgb);
		float bc = luminance(texture(source, uv + vec2(0, 1) * texel).rgb);
		float br = luminance(texture(source, uv + vec2(1, 1) * texel).rgb);
		vec2 edge = vec2(tr + 2.0 * mr + br - tl - 2.0 * ml - bl, bl + 2.0 * bc + br - tl - 2.0 * tc - tr);
		color = mix(dark.rgb, light.rgb, clamp(length(edge) * a, 0.0, 1.0));
	} else if (effect == 19) {
		vec4 sum = vec4(0.0);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				sum += texture(source, uv + vec2(float(x), float(y)) * texel * a);
			}
		}
		color = straight_rgb(sum / 9.0);
		alpha = sum.a / 9.0;
	} else if (effect == 20) {
		float before = luminance(texture(source, uv - texel * b).rgb);
		float after = luminance(texture(source, uv + texel * b).rgb);
		color = vec3(0.5 + (after - before) * a);
	} else if (effect == 21) {
		float tick = floor(TIME * 30.0);
		float row = floor(pixel.y / 2.0);
		float jitter = (hash_pixel(vec2(row, tick)) - 0.5) * b;
		vec2 base = uv + vec2(jitter * texel.x, 0.0);
		vec4 frame = texture(source, base);
		vec3 rgb = straight_rgb(frame);
		vec3 trails = straight_rgb(texture(source, base - vec2(a * texel.x, 0.0)));
		vec3 chroma = trails - vec3(luminance(trails));
		color = vec3(luminance(rgb)) + mix(rgb - vec3(luminance(rgb)), chroma, clamp(a / 12.0, 0.0, 0.8));
		color += (hash_pixel(floor(pixel) + tick) - 0.5) * c;
		alpha = frame.a;
	} else if (effect == 22) {
		color = value < 0.25 ? dark.rgb : value < 0.5 ? middle_dark.rgb : value < 0.75 ? middle_light.rgb : light.rgb;
	} else if (effect == 23) {
		color = mix(color, vec3(1.0) - color, step(a, color));
	} else if (effect == 24) {
		float line_a = abs(mod(pixel.x + pixel.y, a) - a * 0.5);
		float line_b = abs(mod(pixel.x - pixel.y, a) - a * 0.5);
		float ink = max((1.0 - smoothstep(b * 0.5, b * 0.5 + 0.5, line_a)) * (1.0 - step(0.75, value)),
			(1.0 - smoothstep(b * 0.5, b * 0.5 + 0.5, line_b)) * (1.0 - step(0.4, value)));
		color = mix(light.rgb, dark.rgb, ink);
	}
	return mix(original, vec4(clamp(color, 0.0, 1.0) * alpha, alpha), strength);
}
