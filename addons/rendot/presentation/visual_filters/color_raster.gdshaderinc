// Palette reduction and Floyd–Steinberg reference:
// https://imagemagick.org/command-line-options/#dither
// Scale2x neighborhood rules: https://www.scale2x.it/algorithm

vec4 raster_rgba(vec3 color, float alpha) {
	return vec4(clamp(color, 0.0, 1.0) * alpha, alpha);
}

vec3 raster_quantize(vec3 color, float levels, float offset) {
	return floor(clamp(color, 0.0, 1.0) * levels + offset) / levels;
}

vec3 raster_hue(vec3 color, float angle) {
	vec3 axis = vec3(0.57735027);
	return color * cos(angle) + cross(axis, color) * sin(angle)
		+ axis * dot(axis, color) * (1.0 - cos(angle));
}

vec3 raster_curve(vec3 color) {
	vec3 shadows = 1.0 - smoothstep(vec3(0.0), vec3(0.55), color);
	vec3 highlights = smoothstep(vec3(0.45), vec3(1.0), color);
	vec3 mids = 1.0 - shadows - highlights;
	vec3 value = clamp(color + shadows * settings.x + mids * settings.y + highlights * settings.z, 0.0, 1.0);
	if (!has_texture_a) {
		return value;
	}
	float half_texel = 0.5 / float(textureSize(texture_a, 0).x);
	value = mix(vec3(half_texel), vec3(1.0 - half_texel), value);
	return vec3(texture(texture_a, vec2(value.r, 0.5)).r,
		texture(texture_a, vec2(value.g, 0.5)).g, texture(texture_a, vec2(value.b, 0.5)).b);
}

vec3 raster_lut_slice(vec3 color, float slice, float cube_size, float columns, vec2 extent) {
	vec2 origin = vec2(mod(slice, columns), floor(slice / columns)) * cube_size;
	vec2 location = origin + color.rg * (cube_size - 1.0) + 0.5;
	return texture(texture_a, location / extent).rgb;
}

vec3 raster_lut(vec3 color) {
	if (!has_texture_a) {
		vec3 contrast = smoothstep(vec3(0.0), vec3(1.0), color);
		float shadows = 1.0 - luminance(contrast);
		return contrast * vec3(1.05, 0.98, 0.90) + vec3(0.01, 0.025, 0.045) * shadows;
	}
	ivec2 extent = textureSize(texture_a, 0);
	int layout_mode = int(settings.x);
	float short_side = float(min(extent.x, extent.y));
	bool strip = layout_mode == 1 || (layout_mode == 0 && float(max(extent.x, extent.y)) == short_side * short_side);
	float inferred = strip ? short_side : round(pow(float(extent.x) * float(extent.y), 1.0 / 3.0));
	int cube_size = int(settings.y > 0.0 ? settings.y : inferred);
	if (cube_size < 2) {
		return color;
	}
	if (extent.x % cube_size != 0 || extent.y % cube_size != 0) {
		return color;
	}
	int columns = extent.x / cube_size;
	int rows = extent.y / cube_size;
	if (columns * rows < cube_size || (strip && columns != 1 && rows != 1)) {
		return color;
	}
	vec3 input_color = clamp(color, 0.0, 1.0);
	float slice = input_color.b * float(cube_size - 1);
	float lower = floor(slice);
	float upper = min(lower + 1.0, float(cube_size - 1));
	return mix(raster_lut_slice(input_color, lower, float(cube_size), float(columns), vec2(extent)),
		raster_lut_slice(input_color, upper, float(cube_size), float(columns), vec2(extent)), fract(slice));
}

vec3 raster_nearest_palette(vec3 color) {
	vec3 palette[4] = {dark.rgb, middle_dark.rgb, middle_light.rgb, light.rgb};
	vec3 nearest = palette[0];
	float best_distance = 4.0;
	ivec2 extent = textureSize(texture_a, 0);
	bool vertical = extent.y > extent.x;
	int available = has_texture_a ? min(max(extent.x, extent.y), 64) : 4;
	int count = settings.x > 0.0 ? min(int(settings.x), available) : available;
	for (int index = 0; index < count; index++) {
		vec3 candidate;
		if (has_texture_a) {
			ivec2 position = vertical ? ivec2(extent.x / 2, index) : ivec2(index, extent.y / 2);
			candidate = texelFetch(texture_a, position, 0).rgb;
		} else {
			candidate = palette[index];
		}
		vec3 difference = color - candidate;
		float distance_squared = dot(difference, difference);
		if (distance_squared < best_distance) {
			best_distance = distance_squared;
			nearest = candidate;
		}
	}
	return nearest;
}

float raster_noise_threshold(vec2 cell) {
	float center = hash_pixel(cell);
	if (settings.z < 0.5) {
		return center;
	}
	// Subtract the neighborhood mean to suppress low frequencies.
	float around = hash_pixel(cell - vec2(1.0, 0.0)) + hash_pixel(cell + vec2(1.0, 0.0))
		+ hash_pixel(cell - vec2(0.0, 1.0)) + hash_pixel(cell + vec2(0.0, 1.0));
	return clamp(0.5 + (center - around * 0.25) * 0.8, 0.0, 0.99999);
}

vec3 raster_diffuse(sampler2D source, vec2 pixel, vec2 texel, vec3 fallback) {
	// Rasterize one independent tile in scan order so the error cannot cross tile boundaries.
	vec2 base = floor(pixel / 4.0) * 4.0;
	ivec2 local = ivec2(floor(pixel - base));
	int target = local.y * 4 + local.x;
	vec3 errors[16];
	for (int index = 0; index < 16; index++) {
		errors[index] = vec3(0.0);
	}
	float levels = max(1.0, settings.x - 1.0);
	for (int index = 0; index < 16; index++) {
		int x = index % 4;
		int y = index / 4;
		vec2 center = (base + vec2(float(x), float(y)) + 0.5) * texel;
		vec4 sampled = texture(source, center);
		vec3 color = clamp(straight_rgb(sampled) + errors[index], 0.0, 1.0);
		vec3 reduced = raster_quantize(color, levels, 0.5);
		if (index == target) {
			return reduced;
		}
		vec3 error = (color - reduced) * settings.y * sampled.a;
		if (x < 3) {
			errors[index + 1] += error * (7.0 / 16.0);
		}
		if (y < 3) {
			errors[index + 4] += error * (5.0 / 16.0);
			if (x > 0) {
				errors[index + 3] += error * (3.0 / 16.0);
			}
			if (x < 3) {
				errors[index + 5] += error * (1.0 / 16.0);
			}
		}
	}
	return fallback;
}

vec3 raster_mosaic_cell(vec2 pixel, float size, int mode) {
	vec2 grid = pixel / size;
	if (mode == 2) {
		vec2 local = fract(grid);
		bool lower = local.x + local.y < 1.0;
		vec2 center = (floor(grid) + (lower ? 0.33333333 : 0.66666667)) * size;
		vec2 to_border = lower ? local : 1.0 - local;
		float to_diagonal = abs(local.x + local.y - 1.0) * 0.70710678;
		return vec3(center, min(min(to_border.x, to_border.y), to_diagonal) * size);
	}
	float row_height = mode == 0 ? 0.86602540 : 1.0;
	vec2 origin = floor(grid / vec2(1.0, row_height));
	float best = 100.0;
	float second = 100.0;
	vec2 nearest = grid;
	vec2 runner_up = grid;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 cell = origin + vec2(float(x), float(y));
			vec2 center = cell + 0.5;
			if (mode == 0) {
				center = vec2(cell.x + mod(cell.y, 2.0) * 0.5, cell.y * row_height);
			} else {
				center += (vec2(hash_pixel(cell), hash_pixel(cell + 19.7)) - 0.5) * 0.72;
			}
			vec2 difference = grid - center;
			float distance_squared = dot(difference, difference);
			if (distance_squared < best) {
				second = best;
				runner_up = nearest;
				best = distance_squared;
				nearest = center;
			} else if (distance_squared < second) {
				second = distance_squared;
				runner_up = center;
			}
		}
	}
	float border = (second - best) / max(2.0 * length(runner_up - nearest), 0.00001);
	return vec3(nearest * size, border * size);
}

bool raster_same_pixel(vec4 a, vec4 b) {
	return distance(a, b) < 0.045;
}

vec4 raster_scale2x(sampler2D source, vec2 pixel, vec2 texel, float size) {
	vec2 center = (floor(pixel / size) + 0.5) * size * texel;
	vec2 step_size = size * texel;
	vec4 middle = texture(source, center);
	vec4 top = texture(source, center - vec2(0.0, step_size.y));
	vec4 bottom = texture(source, center + vec2(0.0, step_size.y));
	vec4 left = texture(source, center - vec2(step_size.x, 0.0));
	vec4 right = texture(source, center + vec2(step_size.x, 0.0));
	if (raster_same_pixel(top, bottom) || raster_same_pixel(left, right)) {
		return middle;
	}
	vec2 quadrant = fract(pixel / size);
	vec4 horizontal = quadrant.x < 0.5 ? left : right;
	vec4 vertical = quadrant.y < 0.5 ? top : bottom;
	return raster_same_pixel(horizontal, vertical) ? horizontal : middle;
}

float raster_ascii_glyph(vec2 local, float ink) {
	// Bitmaps for space, period, colon, minus, equals, plus, asterisk, hash and at-sign.
	int glyphs[9] = {0, 0x660000, 0x660660, 0xff00, 0xf00f0, 0x6ff60, 0x96ff69, 0xaafafa, 0xe7dd96};
	ivec2 dot_position = ivec2(floor(local * vec2(4.0, 6.0)));
	int index = int(round(clamp(ink, 0.0, 1.0) * 8.0));
	return float((glyphs[index] >> (dot_position.x + dot_position.y * 4)) & 1);
}

float raster_stipple(sampler2D source, vec2 pixel, vec2 texel) {
	float size = max(settings.x, 2.0);
	vec2 grid = pixel / size;
	vec2 base = floor(grid);
	float ink = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 cell = base + vec2(float(x), float(y));
			vec2 center = cell + 0.5 + (vec2(hash_pixel(cell), hash_pixel(cell + 23.4)) - 0.5) * 0.8;
			vec4 sampled = texture(source, center * size * texel);
			float density = clamp(1.0 - luminance(straight_rgb(sampled)), 0.0, 1.0) * sampled.a;
			float radius = min(0.65, 0.45 * settings.y) * sqrt(density);
			float edge = 0.65 / size;
			float dot_ink = step(0.001, density) * (1.0 - smoothstep(radius - edge, radius + edge, length(grid - center)));
			ink = max(ink, dot_ink);
		}
	}
	return ink;
}

vec4 color_raster_pixel(sampler2D source, vec2 uv, vec2 region_uv, vec2 texel, vec4 original) {
	vec3 color = straight_rgb(original);
	float value = luminance(color);
	float alpha = original.a;
	vec2 pixel = uv / texel;
	float a = settings.x;
	float b = settings.y;
	float c = settings.z;

	if (effect == 25) {
		color = raster_curve(color);
	} else if (effect == 26) {
		color = extra_settings.x < 0.5 ? vec3(dot(color, settings))
			: vec3(dot(color, settings), dot(color, settings.zxy), dot(color, settings.yzx));
	} else if (effect == 27) {
		color = raster_lut(color);
	} else if (effect == 28) {
		float balance = smoothstep(max(0.0, a - 0.5), min(1.0, a + 0.5), value);
		vec3 tint = mix(dark.rgb, light.rgb, balance);
		color += (tint - luminance(tint)) * b;
	} else if (effect == 29) {
		float distance_to_key = distance(color, dark.rgb) * 0.57735027;
		float mask = 1.0 - smoothstep(a * 0.5, a, distance_to_key);
		vec3 shifted = raster_hue(color, radians(b));
		color = mix(color, mix(vec3(luminance(shifted)), shifted, c), mask);
	} else if (effect == 30) {
		float distance_to_key = distance(color, dark.rgb) * 0.57735027;
		float selection = b > 0.0 ? 1.0 - smoothstep(max(a - b, 0.0), a + b, distance_to_key)
			: 1.0 - step(a + 0.00001, distance_to_key);
		color = mix(color, light.rgb, selection);
	} else if (effect == 31) {
		color = raster_nearest_palette(color);
	} else if (effect == 32) {
		float offset = raster_noise_threshold(floor(pixel / max(b, 1.0)));
		color = raster_quantize(color, max(1.0, a - 1.0), offset);
	} else if (effect == 33) {
		color = raster_diffuse(source, pixel, texel, color);
	} else if (effect == 34) {
		vec3 cell = raster_mosaic_cell(pixel, max(a, 1.0), int(b));
		vec4 sampled = texture(source, cell.xy * texel);
		color = straight_rgb(sampled);
		alpha = sampled.a;
		if (c > 0.0) {
			color = mix(dark.rgb, color, smoothstep(max(0.0, c - 0.5), c + 0.5, cell.z));
		}
	} else if (effect == 35) {
		return raster_scale2x(source, pixel, texel, max(a, 2.0));
	} else if (effect == 36) {
		float size = max(a, 2.0);
		vec2 grid = pixel / size;
		vec2 center = (floor(grid) + 0.5) * size * texel;
		vec4 sampled = texture(source, center);
		float ink = (1.0 - luminance(straight_rgb(sampled))) * sampled.a;
		color = mix(light.rgb, dark.rgb, raster_ascii_glyph(fract(grid), ink));
	} else if (effect == 37) {
		float spacing = max(a, 2.0);
		vec2 grid = rotate_sample(pixel, radians(b)) / spacing;
		float width = clamp(1.0 - value, 0.0, 1.0) * 0.5;
		float edge = 0.5 / spacing;
		float ink = (1.0 - smoothstep(width - edge, width + edge, abs(fract(grid.y) - 0.5))) * step(0.001, width);
		color = mix(light.rgb, dark.rgb, ink);
	} else if (effect == 38) {
		color = mix(light.rgb, dark.rgb, raster_stipple(source, pixel, texel));
	} else if (effect == 39) {
		vec2 tile = pixel / max(a, 1.0);
		float pattern;
		if (has_texture_a) {
			pattern = luminance(texture(texture_a, fract(tile)).rgb);
		} else if (c < 0.5) {
			float fibers = hash_pixel(floor(tile * vec2(4.0, 13.0)));
			float grain = hash_pixel(floor(tile * 15.0));
			pattern = mix(fibers, grain, 0.55);
		} else {
			vec2 weave = cos(tile * 6.28318531);
			pattern = 0.5 + (weave.x + weave.y + weave.x * weave.y * 0.5) * 0.18;
		}
		color *= 1.0 + (pattern - 0.5) * b;
	} else if (effect == 40) {
		vec3 bleed = color;
		float darkest = value;
		for (int index = 0; index < 8; index++) {
			float angle = float(index) * 0.78539816;
			vec2 offset = vec2(cos(angle), sin(angle)) * a * texel;
			vec4 sampled = texture(source, uv + offset);
			vec3 pigment = mix(color, straight_rgb(sampled), sampled.a);
			float tone = luminance(pigment);
			if (tone < darkest) {
				bleed = pigment;
				darkest = tone;
			}
		}
		color = mix(color, bleed, b);
	}
	return raster_rgba(color, alpha);
}
