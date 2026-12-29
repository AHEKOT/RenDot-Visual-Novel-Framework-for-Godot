vec4 video_rgba(vec3 color, float alpha) {
	return vec4(clamp(color, vec3(0.0), vec3(1.0)) * alpha, alpha);
}

vec4 video_region_sample(sampler2D source, vec2 uv, vec2 region_uv, vec2 region_scale, vec2 target) {
	if (any(lessThan(target, vec2(0.0))) || any(greaterThan(target, vec2(1.0)))) {
		return vec4(0.0);
	}
	return texture(source, uv + (target - region_uv) * region_scale);
}

float video_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 offset = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(hash_pixel(cell), hash_pixel(cell + vec2(1.0, 0.0)), offset.x),
		mix(hash_pixel(cell + vec2(0.0, 1.0)), hash_pixel(cell + 1.0), offset.x), offset.y);
}

vec3 video_ycbcr(vec3 color) {
	float luma = dot(color, vec3(0.299, 0.587, 0.114));
	return vec3(luma, (color.b - luma) * 0.5643, (color.r - luma) * 0.7133);
}

vec3 video_rgb(vec3 signal) {
	return signal.x + vec3(1.402 * signal.z, -0.3441 * signal.y - 0.7141 * signal.z, 1.772 * signal.y);
}

vec3 video_jpeg(sampler2D source, vec2 uv, vec2 pixel, vec2 region_size, vec2 texel, vec4 original, float quality, float block) {
	vec3 color = straight_rgb(original);
	if (quality >= 1.0) {
		return color;
	}
	vec2 origin = floor(pixel / block) * block;
	vec3 dc = vec3(0.0);
	float x1 = 0.0;
	float y1 = 0.0;
	float x2 = 0.0;
	float y2 = 0.0;
	float xy = 0.0;
	// Low block DCT coefficients approximate JPEG ringing at a fixed sample cost.
	// https://www.itu.int/rec/T-REC-T.81
	for (int row = 0; row < 4; row++) {
		for (int column = 0; column < 4; column++) {
			vec2 point = (vec2(float(column), float(row)) + 0.5) * 0.25;
			vec2 sample_point = clamp(origin + point * block, vec2(0.5), region_size - 0.5);
			vec4 sample_color = texture(source, uv + (sample_point - pixel) * texel);
			vec3 signal = video_ycbcr(mix(color, straight_rgb(sample_color), sample_color.a));
			vec2 first = cos(PI * point);
			vec2 second = cos(TAU * point);
			dc += signal;
			x1 += first.x * signal.x;
			y1 += first.y * signal.x;
			x2 += second.x * signal.x;
			y2 += second.y * signal.x;
			xy += first.x * first.y * signal.x;
		}
	}
	float quantization = mix(0.001, 0.20, pow(1.0 - quality, 1.5));
	vec3 dc_step = quantization * vec3(0.62, 0.9, 0.9);
	dc = round(dc / 16.0 / dc_step) * dc_step;
	vec2 low = round(vec2(x1, y1) / 8.0 / quantization) * quantization;
	float high_step = quantization * 1.8;
	vec2 high = round(vec2(x2, y2) / 8.0 / high_step) * high_step;
	float diagonal = round(xy / 4.0 / high_step) * high_step;
	vec2 position = fract(pixel / block);
	vec2 first = cos(PI * position);
	dc.x += dot(low, first) + dot(high, cos(TAU * position)) + diagonal * first.x * first.y;
	return mix(color, video_rgb(dc), min((1.0 - quality) * 1.6, 1.0));
}

vec4 video_warp_pixel(sampler2D source, vec2 uv, vec2 region_uv, vec2 texel, vec4 original) {
	vec2 region_scale = fwidth(uv) / max(fwidth(region_uv), vec2(0.000001));
	vec2 region_size = region_scale / texel;
	vec2 local_texel = 1.0 / max(region_size, vec2(1.0));
	vec2 pixel = region_uv * region_size;
	vec2 aspect = region_size / max(min(region_size.x, region_size.y), 1.0);
	vec3 color = straight_rgb(original);
	float alpha = original.a;
	float a = settings.x;
	float b = settings.y;
	float c = settings.z;
	float d = extra_settings.x;
	if (effect == 62) {
		float glow = 0.0;
		for (int index = 0; index < 8; index++) {
			float angle = float(index) * TAU / 8.0;
			vec2 offset = vec2(cos(angle), sin(angle)) * local_texel * a;
			vec4 inner = video_region_sample(source, uv, region_uv, region_scale, region_uv + offset * 0.45);
			vec4 outer = video_region_sample(source, uv, region_uv, region_scale, region_uv + offset);
			glow += smoothstep(b, b + 0.12, luminance(straight_rgb(inner))) * inner.a * 0.65;
			glow += smoothstep(b, b + 0.12, luminance(straight_rgb(outer))) * outer.a * 0.35;
		}
		glow = clamp(glow / 8.0 * c * light.a, 0.0, 1.0);
		float lit_alpha = alpha + (1.0 - alpha) * glow;
		return vec4(min(original.rgb + light.rgb * glow, vec3(lit_alpha)), lit_alpha);
	}
	if (effect == 63) {
		float frame = floor(TIME * c);
		vec2 cell = floor(pixel / 23.0) + frame * vec2(13.0, 5.0);
		vec2 dust_center = vec2(hash_pixel(cell + 7.4), hash_pixel(cell + 11.6));
		float dust_radius = mix(0.017, 0.087, hash_pixel(cell + 33.5));
		float dust = (1.0 - smoothstep(dust_radius * 0.38, dust_radius, length(fract(pixel / 23.0) - dust_center)))
			* step(1.0 - a * 0.65, hash_pixel(cell + 50.1));
		float stripe = floor(pixel.x / 89.0);
		float scratch_x = (stripe + hash_pixel(vec2(stripe, floor(frame * 0.2)))) * 89.0;
		float scratch = (1.0 - smoothstep(0.35, 1.5, abs(pixel.x - scratch_x)))
			* smoothstep(0.2, 0.59, video_noise(vec2(stripe * 2.56, pixel.y / 73.0 + frame * 0.31)))
			* b * step(0.38, hash_pixel(vec2(stripe, 23.1)));
		color = mix(color, vec3(step(0.50, hash_pixel(cell + 19.0))), dust * 0.85);
		color = mix(color, vec3(step(0.42, hash_pixel(vec2(stripe, 14.7)))), scratch * 0.80);
	} else if (effect == 64) {
		float width = max(c, 0.001);
		float position = (region_uv.x - b + (region_uv.y - 0.5) * 0.35) / width;
		float leak = exp(-position * position) * (0.45 + 0.55 * (1.0 - region_uv.y));
		color += (1.0 - color) * light.rgb * clamp(leak * a * light.a, 0.0, 1.0);
	} else if (effect == 65) {
		float frame = TIME * b;
		float jitter = mix(hash_pixel(vec2(floor(frame), 3.1)), hash_pixel(vec2(floor(frame) + 1.0, 3.1)),
			smoothstep(0.0, 0.65, fract(frame)));
		color *= exp2((jitter - 0.5) * 2.0 * a);
	} else if (effect == 66) {
		float frame = TIME * b;
		vec2 drift = vec2(sin(frame * TAU) + 0.35 * sin(frame * 2.1), sin(frame * 4.06 + 0.7)) * a * 0.65;
		return video_region_sample(source, uv, region_uv, region_scale, region_uv + drift * local_texel);
	} else if (effect == 67) {
		// https://docs.libretro.com/shader/crt_royale/
		float spacing = max(a, 1.0);
		float row = floor(pixel.y / spacing);
		float x = pixel.x / spacing;
		float y = fract(pixel.y / spacing);
		if (int(c) == 1) {
			x += mod(row, 2.0) * 1.5;
		}
		float phase = mod(floor(x), 3.0);
		vec3 stripe = vec3(1.0) - step(vec3(0.5), abs(phase - vec3(0.0, 1.0, 2.0)));
		float opening = 1.0;
		if (int(c) == 1) {
			vec2 spot = (vec2(fract(x), y) - 0.5) * vec2(1.4, 1.0);
			opening = 1.0 - smoothstep(0.24, 0.60, length(spot));
		} else if (int(c) == 2) {
			float slot = fract(pixel.y / (spacing * 2.0) + mod(floor(x / 3.0), 2.0) * 0.5);
			opening = smoothstep(0.02, 0.19, min(slot, 1.0 - slot));
		} else if (int(c) == 3) {
			opening = smoothstep(0.01, 0.13, min(y, 1.0 - y)) * mix(0.6, 1.0, step(0.11, fract(x)));
		}
		color *= mix(vec3(1.0), mix(vec3(0.34), vec3(1.0), stripe) * mix(0.26, 1.0, opening), b);
	} else if (effect == 68) {
		vec3 signal = video_ycbcr(color);
		vec2 offset = vec2(max(a, 1.0) * local_texel.x, 0.0);
		vec4 left_sample = video_region_sample(source, uv, region_uv, region_scale, region_uv - offset);
		vec4 right_sample = video_region_sample(source, uv, region_uv, region_scale, region_uv + offset);
		vec3 left = video_ycbcr(mix(color, straight_rgb(left_sample), left_sample.a));
		vec3 right = video_ycbcr(mix(color, straight_rgb(right_sample), right_sample.a));
		float line = floor(pixel.y);
		bool pal = int(c) == 1;
		float phase = pixel.x * (pal ? TAU / 4.0 : TAU / 3.0) + line * (pal ? PI : TAU / 3.0) + floor(TIME * 30.0) * PI;
		vec2 carrier = vec2(cos(phase), sin(phase) * (pal && mod(line, 2.0) >= 1.0 ? -1.0 : 1.0));
		vec2 chroma = mix(signal.yz, (left.yz + right.yz) * 0.5, 0.70 * clamp(a, 0.0, 1.0));
		chroma += carrier * (left.x - right.x) * b * 0.30;
		signal.x += dot(signal.yz - (left.yz + right.yz) * 0.5, carrier) * b * 0.35;
		color = video_rgb(vec3(signal.x, chroma));
	} else if (effect == 69) {
		float field = mod(floor(TIME * b), 2.0);
		float line = mod(floor(pixel.y / max(a, 1.0)), 2.0);
		color *= 1.0 - c * abs(field - line);
	} else if (effect == 70) {
		if (!has_history || a <= 0.0) {
			return original;
		}
		vec4 previous = texture(history_texture, uv);
		if (c > 0.0) {
			vec2 spread = c * texel;
			previous = previous * 0.40
				+ 0.15 * (texture(history_texture, uv - vec2(spread.x, 0.0)) + texture(history_texture, uv + vec2(spread.x, 0.0))
					+ texture(history_texture, uv - vec2(0.0, spread.y)) + texture(history_texture, uv + vec2(0.0, spread.y)));
		}
		return max(original, previous * a);
	} else if (effect == 71) {
		float frame = floor(TIME * b);
		vec2 cell = floor(pixel / max(a, 1.0)) + frame * vec2(6.7, 2.7);
		float active = step(0.70, hash_pixel(cell));
		vec2 displacement = vec2(hash_pixel(cell + 17.4) - 0.5, (hash_pixel(cell + 66.8) - 0.5) * 0.34) * 2.0;
		return video_region_sample(source, uv, region_uv, region_scale, region_uv + displacement * active * c * local_texel);
	} else if (effect == 72) {
		float stripe = floor(pixel.y / max(a, 1.0));
		float frame = TIME * c;
		float offset = sin(stripe * 1.82 + frame * TAU) * b;
		return video_region_sample(source, uv, region_uv, region_scale, region_uv + vec2(offset * local_texel.x, 0.0));
	} else if (effect == 73) {
		color = video_jpeg(source, uv, pixel, region_size, texel, original, a, max(b, 1.0));
	} else if (effect == 74) {
		bool vertical = int(c) == 1;
		float position = vertical ? region_uv.y : region_uv.x;
		float width = max(b, 0.0001);
		float adjusted = mix(a - width * 0.5, a + width * 0.5, position);
		vec2 target = vertical ? vec2(region_uv.x, adjusted) : vec2(adjusted, region_uv.y);
		return video_region_sample(source, uv, region_uv, region_scale, clamp(target, vec2(0.0), vec2(1.0)));
	} else if (effect == 75) {
		vec2 center = vec2(b, c);
		vec2 delta = region_uv - center;
		float radius = length(delta * aspect);
		return video_region_sample(source, uv, region_uv, region_scale, center + delta * (1.0 + a * radius * radius));
	} else if (effect == 76) {
		vec2 center = vec2(b, c);
		vec2 delta = (region_uv - center) * aspect;
		float influence = 1.0 - smoothstep(0.0, max(d, 0.0001), length(delta));
		vec2 target = center + rotate_sample(delta, radians(a) * influence) / aspect;
		return video_region_sample(source, uv, region_uv, region_scale, target);
	} else if (effect == 77) {
		vec2 delta = (region_uv - 0.5) * aspect;
		float span = TAU / max(a, 1.0);
		float angle = atan(delta.y, delta.x + 0.000001) - radians(b);
		float mirror = abs(mod(angle + span * 0.5, span) - span * 0.5) + radians(b);
		vec2 target = 0.5 + vec2(cos(mirror), sin(mirror)) * length(delta) / aspect;
		return video_region_sample(source, uv, region_uv, region_scale, target);
	} else if (effect == 78) {
		vec2 target;
		if (int(a) == 0) {
			float angle = region_uv.x * TAU - PI;
			target = 0.5 + region_uv.y * 0.5 * vec2(cos(angle), sin(angle)) / aspect;
		} else {
			vec2 delta = (region_uv - 0.5) * aspect;
			target = vec2(atan(delta.y, delta.x + 0.000001) / TAU + 0.5, length(delta) * 2.0);
		}
		return video_region_sample(source, uv, region_uv, region_scale, target);
	} else if (effect == 79) {
		vec2 delta = (region_uv - 0.5) * 2.0;
		float divisor = max(1.0 + a * delta.x + b * delta.y, 0.0001);
		vec2 target = 0.5 + 0.5 * vec2(delta.x + c * delta.y, delta.y) / divisor;
		return video_region_sample(source, uv, region_uv, region_scale, target);
	} else if (effect == 80) {
		vec2 displacement;
		if (has_texture_a) {
			displacement = texture(texture_a, region_uv).rg;
		} else {
			vec2 point = region_uv * aspect * max(c, 0.001);
			displacement = vec2(video_noise(point), video_noise(point + vec2(7.5, 11.6)));
		}
		vec2 target = region_uv + (displacement * 2.0 - 1.0) * vec2(a, b) * local_texel;
		return video_region_sample(source, uv, region_uv, region_scale, target);
	} else if (effect == 81) {
		vec2 direction = vec2(cos(radians(b)), sin(radians(b))) * local_texel;
		vec4 trail = vec4(0.0);
		float strongest = 0.0;
		for (int index = 1; index <= 6; index++) {
			float distance = float(index) / 7.0;
			vec4 sample_color = video_region_sample(source, uv, region_uv, region_scale, region_uv - direction * a * distance);
			float contrast = max(abs(sample_color.a - alpha), abs(luminance(sample_color.rgb) - luminance(original.rgb)));
			float weight = contrast * (1.0 - distance * 0.73);
			if (weight > strongest) {
				trail = sample_color;
				strongest = weight;
			}
		}
		return mix(original, trail, c * strongest);
	} else if (effect == 82) {
		float distance = length(color - dark.rgb) / sqrt(3.0);
		float keep = smoothstep(a, a + max(b, 0.0001), distance);
		vec3 key_chroma = dark.rgb - luminance(dark.rgb);
		vec3 chroma = color - luminance(color);
		float spill = max(dot(chroma, key_chroma), 0.0) / max(dot(key_chroma, key_chroma), 0.00001);
		color -= key_chroma * spill * c * (1.0 - smoothstep(a, a + max(b * 3.0, 0.0001), distance));
		alpha *= keep;
	} else if (effect == 83) {
		float cutoff = b > 0.0 ? smoothstep(a - b * 0.5, a + b * 0.5, alpha) : step(a, alpha);
		alpha *= cutoff;
	} else if (effect == 84) {
		float mask = 1.0 - smoothstep(0.16, 0.71, length(region_uv - 0.5));
		if (has_texture_a) {
			vec4 sample_mask = texture(texture_a, region_uv);
			mask = int(a) == 0 ? sample_mask.a : (int(a) == 1 ? sample_mask.r : luminance(sample_mask.rgb));
		}
		alpha *= int(b) == 1 ? 1.0 - mask : mask;
	} else if (effect == 85) {
		if (a <= 0.0) {
			return original;
		}
		if (a >= 1.0) {
			return vec4(0.0);
		}
		vec2 point = pixel / max(b, 1.0);
		float mask = int(d) == 1 ? hash_pixel(floor(point)) : video_noise(point);
		if (int(d) == 2 && has_texture_a) {
			vec4 sample_mask = texture(texture_a, region_uv);
			mask = luminance(sample_mask.rgb) * sample_mask.a;
		}
		float width = max(c, 0.0001);
		float cutoff = mix(-width, 1.0, a);
		float edge = smoothstep(cutoff, cutoff + width, mask);
		color = mix(color, light.rgb, (1.0 - smoothstep(cutoff + width * 0.35, cutoff + width * 1.5, mask)) * light.a);
		alpha *= edge;
	}
	return video_rgba(color, alpha);
}
