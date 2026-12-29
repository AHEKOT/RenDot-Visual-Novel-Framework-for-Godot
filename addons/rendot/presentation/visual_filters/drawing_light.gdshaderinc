vec4 dl_rgba(vec3 color, float alpha) {
	return vec4(clamp(color, 0.0, 1.0) * alpha, alpha);
}

vec2 dl_direction(float angle) {
	return vec2(cos(angle), sin(angle));
}

vec4 dl_gaussian(sampler2D source, vec2 uv, vec2 span) {
	vec4 sum = texture(source, uv) * 0.2;
	for (int i = 0; i < 8; i++) {
		vec2 ray = dl_direction(float(i) * 0.78539816) * span;
		sum += texture(source, uv + ray * 0.5) * 0.075;
		sum += texture(source, uv + ray) * 0.025;
	}
	return sum;
}

void dl_alpha_bounds(sampler2D source, vec2 uv, vec2 span, vec4 original, out float lowest, out vec4 highest) {
	lowest = original.a;
	highest = original;
	for (int i = 0; i < 8; i++) {
		vec2 ray = dl_direction(float(i) * 0.78539816) * span;
		for (int ring = 1; ring <= 3; ring++) {
			vec4 neighbor = texture(source, uv + ray * (float(ring) / 3.0));
			lowest = min(lowest, neighbor.a);
			if (neighbor.a > highest.a) {
				highest = neighbor;
			}
		}
	}
}

float dl_edge(sampler2D source, vec2 uv, vec2 span, float value) {
	vec4 left = texture(source, uv - vec2(span.x, 0.0));
	vec4 right = texture(source, uv + vec2(span.x, 0.0));
	vec4 top = texture(source, uv - vec2(0.0, span.y));
	vec4 bottom = texture(source, uv + vec2(0.0, span.y));
	float horizontal = mix(value, luminance(straight_rgb(right)), right.a) -
		mix(value, luminance(straight_rgb(left)), left.a);
	float vertical = mix(value, luminance(straight_rgb(bottom)), bottom.a) -
		mix(value, luminance(straight_rgb(top)), top.a);
	return length(vec2(horizontal, vertical));
}

vec3 dl_kuwahara(sampler2D source, vec2 uv, vec2 span, vec3 original) {
	vec3 best = original;
	float lowest_variance = 1e9;
	for (int quadrant = 0; quadrant < 4; quadrant++) {
		vec2 side = vec2(quadrant % 2 == 0 ? 1.0 : -1.0, quadrant < 2 ? 1.0 : -1.0);
		vec4 sum = vec4(0.0);
		float squared = 0.0;
		for (int y = 0; y <= 2; y++) {
			for (int x = 0; x <= 2; x++) {
				vec4 neighbor = texture(source, uv + vec2(float(x), float(y)) * side * span * 0.5);
				float value = luminance(straight_rgb(neighbor));
				squared += value * value * neighbor.a;
				sum += neighbor;
			}
		}
		if (sum.a > 0.0) {
			vec3 mean = straight_rgb(sum);
			float value = luminance(mean);
			float variance = squared / sum.a - value * value;
			if (variance < lowest_variance) {
				lowest_variance = variance;
				best = mean;
			}
		}
	}
	return best;
}

vec3 dl_oil_paint(sampler2D source, vec2 uv, vec2 span, int bins, vec3 original) {
	vec4 buckets[16];
	for (int i = 0; i < 16; i++) {
		buckets[i] = vec4(0.0);
	}
	for (int y = -2; y <= 2; y++) {
		for (int x = -2; x <= 2; x++) {
			vec4 neighbor = texture(source, uv + vec2(float(x), float(y)) * span * 0.5);
			float value = clamp(luminance(straight_rgb(neighbor)), 0.0, 1.0);
			int bucket = min(int(value * float(bins)), bins - 1);
			buckets[bucket] += neighbor;
		}
	}
	int chosen = min(int(clamp(luminance(original), 0.0, 1.0) * float(bins)), bins - 1);
	for (int i = 0; i < bins; i++) {
		if (buckets[i].a > buckets[chosen].a) {
			chosen = i;
		}
	}
	return buckets[chosen].a > 0.0 ? straight_rgb(buckets[chosen]) : original;
}

vec4 dl_median(sampler2D source, vec2 uv, vec2 span, vec4 original) {
	vec4 neighbors[9];
	float values[9];
	for (int i = 0; i < 9; i++) {
		vec2 offset = vec2(float(i % 3 - 1), float(i / 3 - 1)) * span;
		neighbors[i] = texture(source, uv + offset);
		values[i] = luminance(neighbors[i].rgb) + neighbors[i].a;
	}
	float center_value = luminance(original.rgb) + original.a;
	float closest_gap = 3.0;
	vec4 median = original;
	// Rank the vector samples by alpha and brightness to preserve their colors.
	for (int i = 0; i < 9; i++) {
		int lower = 0;
		int higher = 0;
		for (int j = 0; j < 9; j++) {
			lower += values[j] < values[i] ? 1 : 0;
			higher += values[j] > values[i] ? 1 : 0;
		}
		float gap = abs(values[i] - center_value);
		if (lower <= 4 && higher <= 4 && gap < closest_gap) {
			median = neighbors[i];
			closest_gap = gap;
		}
	}
	return median;
}

float dl_radial_distance(vec2 region_uv, vec2 center, vec2 texel) {
	vec2 delta = region_uv - center;
	float aspect = length(dFdy(region_uv)) / max(length(dFdx(region_uv)), 0.00001);
	if (aspect <= 0.00001) {
		aspect = texel.y / texel.x;
	}
	return length(delta * vec2(aspect, 1.0));
}

vec2 dl_region_offset(vec2 region_delta, vec2 uv, vec2 region_uv) {
	vec2 dx = dFdx(region_uv);
	vec2 dy = dFdy(region_uv);
	float determinant = dx.x * dy.y - dx.y * dy.x;
	if (abs(determinant) < 1e-12) {
		return region_delta;
	}
	vec2 pixels = vec2(region_delta.x * dy.y - region_delta.y * dy.x,
		dx.x * region_delta.y - dx.y * region_delta.x) / determinant;
	return dFdx(uv) * pixels.x + dFdy(uv) * pixels.y;
}

vec4 drawing_light_pixel(sampler2D source, vec2 uv, vec2 region_uv, vec2 texel, vec4 original) {
	float a = settings.x;
	float b = settings.y;
	float c = settings.z;
	vec3 color = straight_rgb(original);
	float value = luminance(color);
	vec2 span = a * texel;
	vec2 pixel = uv / texel;

	if (effect == 41) {
		float narrow = luminance(straight_rgb(dl_gaussian(source, uv, span * 0.45)));
		float wide = luminance(straight_rgb(dl_gaussian(source, uv, span)));
		float ink = clamp((wide - narrow - c) * b, 0.0, 1.0);
		return dl_rgba(mix(light.rgb, dark.rgb, ink), original.a);
	}
	if (effect == 42) {
		float eroded;
		vec4 expanded;
		dl_alpha_bounds(source, uv, span, original, eroded, expanded);
		return b < 0.5 ? dl_rgba(color, eroded) : expanded;
	}
	if (effect == 43) {
		vec2 ray = dl_direction(radians(b)) * span;
		float light_side = texture(source, uv + ray).a;
		float shadow_side = texture(source, uv - ray).a;
		float relief = clamp((shadow_side - light_side) * c, -1.0, 1.0);
		return dl_rgba(color + relief * (relief > 0.0 ? (1.0 - color) : color), original.a);
	}
	if (effect == 44) {
		float inner = 0.0;
		float outer = 0.0;
		for (int i = 0; i < 8; i++) {
			vec2 ray = dl_direction(float(i) * 0.78539816) * span;
			for (int ring = 1; ring <= 3; ring++) {
				float distance_from_center = float(ring) / 3.0;
				float opacity = texture(source, uv + ray * distance_from_center).a;
				float falloff = pow(1.0 - 0.9 * distance_from_center, max(b, 0.01));
				inner = max(inner, (1.0 - opacity) * falloff);
				outer = max(outer, opacity * falloff);
			}
		}
		vec4 base = c >= 0.5 ? dl_rgba(mix(color, light.rgb, inner * light.a), original.a) : original;
		return c >= 0.5 && c < 1.5 ? base : base + dl_rgba(light.rgb, outer * light.a) * (1.0 - base.a);
	}
	if (effect == 45) {
		vec2 shift = dl_direction(radians(b)) * span;
		float shadow = dl_gaussian(source, uv - shift, c * texel).a;
		return original + dl_rgba(dark.rgb, shadow * dark.a) * (1.0 - original.a);
	}
	if (effect == 46) {
		float paper = clamp(value / max(luminance(straight_rgb(dl_gaussian(source, uv, span))), 0.001), 0.0, 1.0);
		float graphite = hash_pixel(floor(vec2(pixel.x + pixel.y * 0.45, pixel.y) / vec2(3.0, 1.0)));
		paper = clamp(paper - b * graphite * (1.0 - 0.65 * paper), 0.0, 1.0);
		vec3 pencil = mix(dark.rgb, light.rgb, paper);
		return dl_rgba(c < 0.5 ? pencil : mix(pencil * mix(color, vec3(1.0), 0.35), pencil, paper), original.a);
	}
	if (effect == 47) {
		float size = max(a, 1.0);
		float fine = hash_pixel(floor(pixel));
		if (c < 0.5) {
			float grain = mix(hash_pixel(floor(pixel / size)), fine, 0.35);
			float deposit = smoothstep(0.06, 0.86, 1.0 - value + (grain - 0.5) * b);
			return dl_rgba(mix(light.rgb, dark.rgb, deposit), original.a);
		}
		vec2 stroke = rotate_sample(pixel, -0.32) / vec2(size * 3.0, size * 0.55);
		float grain = mix(hash_pixel(floor(stroke)), fine, 0.25);
		float deposit = smoothstep(0.25, 0.96, value + (grain - 0.65) * b);
		return dl_rgba(mix(dark.rgb, light.rgb, deposit), original.a);
	}
	if (effect == 48) {
		vec3 wash = straight_rgb(dl_gaussian(source, uv, span));
		float pool = dl_edge(source, uv, span * 0.5, value);
		float paper = hash_pixel(floor(pixel)) * 0.65 + hash_pixel(floor(pixel / 4.0)) * 0.35;
		color = mix(wash, light.rgb, 0.14 + 0.2 * paper * c) * (1.0 - clamp(pool * b * 0.65, 0.0, 0.75));
		color += (paper - 0.5) * c * 0.16;
		return dl_rgba(color, original.a);
	}
	if (effect == 49) {
		float angle = radians(b);
		float size = max(a, 1.0);
		vec2 shape = c < 0.5 ? vec2(2.8, 0.75) : vec2(2.0, 1.0);
		if (c >= 1.5 && c < 2.5) {
			shape = vec2(1.0);
		}
		vec2 grid = rotate_sample(pixel, -angle) / (size * shape);
		grid.x += 0.5 * mod(floor(grid.y), 2.0);
		vec2 cell = floor(grid);
		vec2 center = cell + 0.5;
		center.x -= 0.5 * mod(cell.y, 2.0);
		vec4 pigment = texture(source, rotate_sample(center * size * shape, angle) * texel);
		vec2 local = 2.0 * fract(grid) - 1.0;
		float grain = hash_pixel(floor(pixel));
		float coverage = 0.0;
		if (c < 0.5) {
			float bristle = hash_pixel(vec2(cell.x, floor(grid.y * 13.0)));
			coverage = (1.0 - smoothstep(0.55, 1.0, abs(local.y) + 0.2 * abs(local.x))) * smoothstep(0.14, 0.63, bristle);
		} else if (c < 1.5) {
			coverage = 1.0 - smoothstep(0.75, 1.08, length(local * vec2(0.55, 1.0)));
		} else if (c < 2.5) {
			coverage = (1.0 - smoothstep(0.36, 1.0, length(local))) * smoothstep(0.22, 0.65, grain);
		} else {
			coverage = 1.0 - smoothstep(0.76, 0.94, max(abs(local.x + 0.25 * local.y), abs(local.y)));
		}
		vec3 painted = straight_rgb(pigment) * mix(0.83, 1.17, hash_pixel(cell));
		return dl_rgba(mix(color, painted, coverage * pigment.a), original.a);
	}
	if (effect == 50) {
		return dl_rgba(dl_oil_paint(source, uv, span, clamp(int(b), 2, 16), color), original.a);
	}
	if (effect == 51 || effect == 52) {
		vec3 flattened = dl_kuwahara(source, uv, span, color);
		if (effect == 52) {
			float levels = max(b - 1.0, 1.0);
			flattened = floor(clamp(flattened, 0.0, 1.0) * levels + 0.5) / levels;
			float seam = smoothstep(0.06, 0.4, dl_edge(source, uv, texel * 1.5, value)) * c;
			flattened = mix(flattened, dark.rgb, clamp(seam, 0.0, 1.0));
		}
		return dl_rgba(flattened, original.a);
	}
	if (effect == 53) {
		return dl_gaussian(source, uv, span);
	}
	if (effect == 54) {
		vec2 path = dl_direction(radians(b)) * span;
		vec4 sum = vec4(0.0);
		for (int i = -4; i <= 4; i++) {
			sum += texture(source, uv + path * (float(i) / 8.0));
		}
		return sum / 9.0;
	}
	if (effect == 55) {
		vec2 center = extra_settings.xy;
		vec2 radial = dl_region_offset(region_uv - center, uv, region_uv) / texel;
		int samples = clamp(int(c), 3, 17);
		vec4 sum = vec4(0.0);
		for (int i = 0; i < samples; i++) {
			float t = float(i) / float(samples - 1);
			vec2 offset = b < 0.5 ? -radial * a * t : rotate_sample(radial, a * (t - 0.5)) - radial;
			sum += texture(source, uv + offset * texel);
		}
		return sum / float(samples);
	}
	if (effect == 56) {
		float arc = 6.2831853 / max(b, 3.0);
		float rotation = radians(c);
		vec4 sum = original;
		for (int i = 1; i <= 16; i++) {
			float theta = float(i) * 2.39996323;
			float radius = sqrt(float(i) / 16.0) * cos(arc * 0.5) / cos(mod(theta, arc) - arc * 0.5);
			sum += texture(source, uv + dl_direction(theta + rotation) * span * radius);
		}
		return sum / 17.0;
	}
	if (effect == 57) {
		vec3 low_pass = straight_rgb(dl_gaussian(source, uv, span));
		return dl_rgba(color + (color - low_pass) * b, original.a);
	}
	if (effect == 58) {
		return dl_median(source, uv, span, original);
	}
	if (effect == 59) {
		vec4 sum = original;
		float weight_sum = 1.0;
		float sigma = max(b, 0.001);
		for (int y = -2; y <= 2; y++) {
			for (int x = -2; x <= 2; x++) {
				if (x != 0 || y != 0) {
					vec2 offset = vec2(float(x), float(y)) * 0.5;
					vec4 neighbor = texture(source, uv + offset * span);
					vec4 difference = neighbor - original;
					float weight = exp(-2.0 * dot(offset, offset) - dot(difference, difference) / (2.0 * sigma * sigma));
					sum += neighbor * weight;
					weight_sum += weight;
				}
			}
		}
		return sum / weight_sum;
	}
	if (effect == 60) {
		vec3 glow = vec3(0.0);
		for (int i = 0; i < 8; i++) {
			vec2 ray = dl_direction(float(i) * 0.78539816) * span;
			for (int ring = 1; ring <= 2; ring++) {
				vec4 neighbor = texture(source, uv + ray * (float(ring) * 0.5));
				float highlight = smoothstep(b - 0.15, b + 0.15, luminance(straight_rgb(neighbor)));
				glow += neighbor.rgb * highlight * (ring == 1 ? 0.085 : 0.04);
			}
		}
		glow *= c;
		float alpha = clamp(original.a + max(glow.r, max(glow.g, glow.b)) * (1.0 - original.a), 0.0, 1.0);
		return vec4(min(original.rgb + glow, vec3(alpha)), alpha);
	}
	if (effect == 61) {
		vec2 origin = vec2(b, c);
		float distance_to_light = dl_radial_distance(region_uv, origin, texel);
		float core = exp(-distance_to_light * 18.0) * 0.85;
		vec2 delta = abs(region_uv - origin);
		float streak = exp(-delta.x * 5.0 - delta.y * 120.0) * 0.23;
		vec2 axis = vec2(0.5) - origin;
		float ghost = 0.0;
		for (int i = 1; i <= 4; i++) {
			vec2 position = origin + axis * (0.55 + float(i) * 0.45);
			float distance_to_ghost = dl_radial_distance(region_uv, position, texel);
			float radius = 0.017 + float(i) * 0.016;
			ghost += (1.0 - smoothstep(radius * 0.7, radius, distance_to_ghost)) * 0.055;
		}
		float flare = clamp((core + streak + ghost) * a * light.a, 0.0, 1.0);
		float alpha = original.a + flare * (1.0 - original.a);
		return vec4(min(original.rgb + light.rgb * flare, vec3(alpha)), alpha);
	}
	return original;
}
