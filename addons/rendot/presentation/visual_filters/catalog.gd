@tool
extends RefCounted
## Filter IDs and parameter keys are part of the saved game configuration.
const SCOPES := {
	"screen": "Full Screen", "characters": "Character Sprites",
	"backgrounds": "Backgrounds", "stage": "Full Screen (No UI)",
}
# Parameters use [display name, default, minimum, maximum, step, unit].
# Color and optional Texture2D parameters use [display name, default]. Choices add an array of labels.
const FILTERS := {
	"pixelate": ["Pixelate", 1, {"p0": ["Pixel Size", 4, 1, 64, 1, " px"]}],
	"bayer": ["Ordered Dither", 2, {"p0": ["Color Levels", 6, 2, 32, 1, ""], "p1": ["Cell Size", 1, 1, 8, 1, " px"], "p2": ["Pattern", 1, ["Bayer 2×2", "Bayer 4×4", "Bayer 8×8", "Checkerboard"]]}],
	"posterize": ["Posterize", 3, {"p0": ["Color Levels", 5, 2, 32, 1, ""]}],
	"threshold": ["Threshold", 4, {"p0": ["Threshold", 0.5, 0, 1, 0.01, ""]}],
	"grayscale": ["Grayscale", 5, {}],
	"sepia": ["Sepia", 6, {}],
	"invert": ["Invert", 7, {}],
	"gradient_map": ["Gradient Map", 8, {"dark": ["Shadows", Color("#202440")], "light": ["Highlights", Color("#ffddaa")]}],
	"brightness_contrast": ["Brightness / Contrast", 9, {"p0": ["Brightness", 0, -1, 1, 0.01, ""], "p1": ["Contrast", 1.2, 0, 3, 0.01, ""]}],
	"hue_saturation": ["Hue / Saturation", 10, {"p0": ["Hue Shift", 0, -180, 180, 1, "°"], "p1": ["Saturation", 1.4, 0, 2, 0.01, ""]}],
	"halftone": ["Halftone", 11, {"p0": ["Dot Spacing", 6, 2, 32, 1, " px"], "p1": ["Angle", 15, 0, 90, 1, "°"], "p2": ["Pattern", 0, ["Dots", "Lines", "Diamonds", "CMYK"]], "dark": ["Ink", Color("#211a26")], "light": ["Paper", Color("#f9e8cf")]}],
	"film_grain": ["Film Grain", 12, {"p0": ["Grain Size", 2, 1, 12, 1, " px"], "p1": ["Amount", 0.16, 0, 0.8, 0.01, ""], "p2": ["Animation Rate", 12, 0, 24, 1, " fps"]}],
	"scanlines": ["CRT Scanlines", 13, {"p0": ["Line Spacing", 4, 2, 24, 1, " px"], "p1": ["Line Darkness", 0.35, 0, 1, 0.01, ""]}],
	"rgb_shift": ["RGB Shift", 14, {"p0": ["Channel Offset", 3, 0, 24, 1, " px"]}],
	"vignette": ["Vignette", 15, {"p0": ["Radius", 0.7, 0.1, 1.4, 0.01, ""], "p1": ["Softness", 0.45, 0.05, 1, 0.01, ""], "dark": ["Edge Color", Color.BLACK]}],
	"wave": ["Wave Distortion", 16, {"p0": ["Amplitude", 4, 0, 24, 1, " px"], "p1": ["Wavelength", 36, 4, 128, 1, " px"], "p2": ["Speed", 1, -6, 6, 0.1, ""]}],
	"outline": ["Outline", 17, {"p0": ["Width", 2, 1, 12, 1, " px"], "dark": ["Outline Color", Color("#19141e")]}],
	"sobel": ["Sobel Edges", 18, {"p0": ["Edge Gain", 1.5, 0.1, 5, 0.1, ""], "dark": ["Field", Color.BLACK], "light": ["Line Color", Color.WHITE]}],
	"box_blur": ["Box Blur", 19, {"p0": ["Spread", 2, 1, 12, 1, " px"]}],
	"emboss": ["Emboss", 20, {"p0": ["Relief", 1.2, 0.1, 4, 0.1, ""], "p1": ["Spacing", 1, 1, 8, 1, " px"]}],
	"vhs": ["VHS", 21, {"p0": ["Chroma Bleed", 5, 0, 24, 1, " px"], "p1": ["Tracking Jitter", 3, 0, 24, 1, " px"], "p2": ["Noise", 0.08, 0, 0.45, 0.01, ""]}],
	"palette": ["Four-Color Palette", 22, {"dark": ["Dark", Color("#0f380f")], "light": ["Light", Color("#9bbc0f")], "middle_dark": ["Midtone Dark", Color("#306230")], "middle_light": ["Midtone Light", Color("#8bac0f")]}],
	"solarize": ["Solarize", 23, {"p0": ["Threshold", 0.5, 0, 1, 0.01, ""]}],
	"crosshatch": ["Crosshatch", 24, {"p0": ["Line Spacing", 7, 3, 24, 1, " px"], "p1": ["Line Width", 1, 0.5, 3, 0.1, " px"], "dark": ["Ink", Color("#211a26")], "light": ["Paper", Color("#f9e8cf")]}],
	"curves": ["Curves", 25, {"p0": ["Shadows", -0.12, -0.5, 0.5, 0.01, ""], "p1": ["Midtones", 0, -0.5, 0.5, 0.01, ""], "p2": ["Highlights", 0.12, -0.5, 0.5, 0.01, ""], "texture_a": ["Curve Texture", null]}],
	"channel_mixer": ["Channel Mixer", 26, {"p0": ["Red", 0.5, -2, 2, 0.01, ""], "p1": ["Green", 0.4, -2, 2, 0.01, ""], "p2": ["Blue", 0.1, -2, 2, 0.01, ""], "p3": ["Output", 0, ["Monochrome", "RGB"]]}],
	"lut_3d": ["3D LUT", 27, {"p0": ["Layout", 0, ["Auto", "Strip", "Grid"]], "p1": ["Cube Size (0 = Auto)", 0, 0, 64, 1, ""], "texture_a": ["LUT Texture", null]}],
	"split_toning": ["Split Toning", 28, {"p0": ["Balance", 0.5, 0.05, 0.95, 0.01, ""], "p1": ["Saturation", 0.7, 0, 1, 0.01, ""], "dark": ["Shadows", Color("#294b78")], "light": ["Highlights", Color("#f9a255")]}],
	"selective_color": ["Selective Color", 29, {"p0": ["Range", 0.35, 0.01, 1, 0.01, ""], "p1": ["Hue Shift", 65, -180, 180, 1, "°"], "p2": ["Saturation", 1.2, 0, 2, 0.01, ""], "dark": ["Target Color", Color("#ba7860")]}],
	"palette_swap": ["Palette Swap", 30, {"p0": ["Tolerance", 0.18, 0.001, 1, 0.01, ""], "p1": ["Softness", 0.1, 0.001, 0.5, 0.01, ""], "dark": ["Source Color", Color("#614a65")], "light": ["Replacement Color", Color("#407f78")]}],
	"palette_quantization": ["Palette Quantization", 31, {"p0": ["Palette Colors", 4, 2, 64, 1, ""], "dark": ["Color 1", Color("#222538")], "middle_dark": ["Color 2", Color("#5d4d68")], "middle_light": ["Color 3", Color("#bd8072")], "light": ["Color 4", Color("#f5d6a1")], "texture_a": ["Palette Strip", null]}],
	"noise_dither": ["Noise Dither", 32, {"p0": ["Color Levels", 4, 2, 32, 1, ""], "p1": ["Cell Size", 1, 1, 12, 1, " px"], "p2": ["Distribution", 0, ["White Noise", "Blue Noise"]]}],
	"error_diffusion": ["Error Diffusion", 33, {"p0": ["Color Levels", 3, 2, 32, 1, ""], "p1": ["Diffusion", 1, 0, 1, 0.01, ""]}],
	"mosaic_cells": ["Mosaic Cells", 34, {"p0": ["Cell Size", 16, 3, 128, 1, " px"], "p1": ["Shape", 1, ["Hexagonal", "Crystalline", "Triangular"]], "p2": ["Seam Width", 1, 0, 6, 0.25, " px"], "dark": ["Seam Color", Color("#333041")]}],
	"pixel_art_scaling": ["Pixel Art Scaling", 35, {"p0": ["Source Pixel Size", 6, 2, 48, 2, " px"]}],
	"ascii_art": ["ASCII Art", 36, {"p0": ["Cell Size", 14, 5, 64, 1, " px"], "dark": ["Ink", Color("#d8ffd0")], "light": ["Background", Color("#142421")]}],
	"engrave": ["Engrave", 37, {"p0": ["Line Spacing", 7, 2, 32, 1, " px"], "p1": ["Angle", 21, 0, 180, 1, "°"], "dark": ["Ink", Color("#29232c")], "light": ["Paper", Color("#f4dfb9")]}],
	"stippling": ["Stippling", 38, {"p0": ["Dot Spacing", 8, 2, 48, 1, " px"], "p1": ["Dot Size", 0.8, 0.1, 2, 0.05, ""], "dark": ["Ink", Color("#29232c")], "light": ["Paper", Color("#f4dfb9")]}],
	"surface_texture": ["Surface Texture", 39, {"p0": ["Tile Size", 16, 2, 512, 1, " px"], "p1": ["Depth", 0.28, 0, 1, 0.01, ""], "p2": ["Surface", 0, ["Paper", "Canvas"]], "texture_a": ["Surface Texture", null]}],
	"ink_bleed": ["Ink Bleed", 40, {"p0": ["Radius", 3, 1, 24, 1, " px"], "p1": ["Spread", 0.75, 0, 1, 0.01, ""]}],
	"dog_lines": ["DoG Lines", 41, {"p0": ["Radius", 3, 1, 16, 1, " px"], "p1": ["Sharpness", 2.6, 0.25, 6, 0.05, ""], "p2": ["Threshold", 0.035, 0, 0.25, 0.005, ""], "dark": ["Ink", Color("#221d24")], "light": ["Field", Color("#fff1db")]}],
	"alpha_morphology": ["Alpha Morphology", 42, {"p0": ["Radius", 3, 1, 24, 1, " px"], "p1": ["Operation", 1, ["Erode", "Dilate"]]}],
	"bevel": ["Bevel", 43, {"p0": ["Width", 6, 1, 48, 1, " px"], "p1": ["Light Angle", -45, -180, 180, 1, "°"], "p2": ["Contrast", 0.65, 0, 2, 0.01, ""]}],
	"edge_glow": ["Edge Glow", 44, {"p0": ["Radius", 8, 1, 64, 1, " px"], "p1": ["Falloff", 1, 0.2, 6, 0.05, ""], "p2": ["Side", 2, ["Outside", "Inside", "Both"]], "light": ["Glow Color", Color("#ffbb66")]}],
	"drop_shadow": ["Drop Shadow", 45, {"p0": ["Distance", 12, 0, 128, 1, " px"], "p1": ["Angle", 55, -180, 180, 1, "°"], "p2": ["Softness", 7, 0, 64, 1, " px"], "dark": ["Shadow Color", Color("#151325b0")]}],
	"pencil_sketch": ["Pencil Sketch", 46, {"p0": ["Radius", 2, 1, 16, 1, " px"], "p1": ["Paper Texture", 0.35, 0, 1, 0.01, ""], "p2": ["Media", 0, ["Graphite", "Colored Pencil"]], "dark": ["Pencil", Color("#2e2c33")], "light": ["Paper", Color("#faf3e7")]}],
	"charcoal_chalk": ["Charcoal / Chalk", 47, {"p0": ["Grain Size", 3, 1, 16, 1, " px"], "p1": ["Grain", 0.55, 0, 1, 0.01, ""], "p2": ["Media", 0, ["Charcoal", "Chalk"]], "dark": ["Dark Color", Color("#28232a")], "light": ["Light Color", Color("#fff0ce")]}],
	"watercolor": ["Watercolor", 48, {"p0": ["Spread", 6, 1, 32, 1, " px"], "p1": ["Edge Pooling", 0.7, 0, 2, 0.01, ""], "p2": ["Granulation", 0.2, 0, 1, 0.01, ""], "light": ["Paper", Color("#f4e7ce")]}],
	"brush_strokes": ["Brush Strokes", 49, {"p0": ["Stroke Size", 12, 2, 72, 1, " px"], "p1": ["Angle", -24, -180, 180, 1, "°"], "p2": ["Tool", 0, ["Dry Brush", "Marker", "Sponge", "Palette Knife"]]}],
	"oil_paint": ["Oil Paint", 50, {"p0": ["Radius", 5, 1, 24, 1, " px"], "p1": ["Tonal Bins", 8, 2, 16, 1, ""]}],
	"kuwahara": ["Kuwahara", 51, {"p0": ["Radius", 5, 1, 24, 1, " px"]}],
	"paper_cutout": ["Paper Cutout", 52, {"p0": ["Radius", 5, 1, 24, 1, " px"], "p1": ["Color Levels", 5, 2, 16, 1, ""], "p2": ["Edge Amount", 0.28, 0, 1, 0.01, ""], "dark": ["Edge Color", Color("#403142")]}],
	"gaussian_blur": ["Gaussian Blur", 53, {"p0": ["Radius", 5, 1, 64, 1, " px"]}],
	"motion_blur": ["Motion Blur", 54, {"p0": ["Length", 24, 1, 128, 1, " px"], "p1": ["Angle", 0, -180, 180, 1, "°"]}],
	"radial_blur": ["Radial Blur", 55, {"p0": ["Amount", 0.22, 0, 1, 0.01, ""], "p1": ["Motion", 0, ["Zoom", "Spin"]], "p2": ["Samples", 13, 3, 17, 1, ""], "p3": ["Center X", 0.5, 0, 1, 0.01, ""], "p4": ["Center Y", 0.5, 0, 1, 0.01, ""]}],
	"lens_blur": ["Lens Blur", 56, {"p0": ["Radius", 10, 1, 64, 1, " px"], "p1": ["Aperture Blades", 6, 3, 12, 1, ""], "p2": ["Rotation", 0, 0, 180, 1, "°"]}],
	"sharpen": ["Sharpen", 57, {"p0": ["Radius", 2, 1, 20, 1, " px"], "p1": ["Gain", 0.8, 0, 4, 0.01, ""]}],
	"median_filter": ["Median Filter", 58, {"p0": ["Sample Radius", 2, 1, 12, 1, " px"]}],
	"bilateral_filter": ["Bilateral Filter", 59, {"p0": ["Radius", 5, 1, 32, 1, " px"], "p1": ["Range Sigma", 0.15, 0.01, 1, 0.01, ""]}],
	"bloom": ["Bloom", 60, {"p0": ["Radius", 16, 1, 96, 1, " px"], "p1": ["Threshold", 0.72, 0, 1, 0.01, ""], "p2": ["Gain", 1.1, 0, 5, 0.05, ""]}],
	"lens_flare": ["Lens Flare", 61, {"p0": ["Intensity", 0.38, 0, 1, 0.01, ""], "p1": ["Position X", 0.23, 0, 1, 0.01, ""], "p2": ["Position Y", 0.24, 0, 1, 0.01, ""], "light": ["Tint", Color("#ffd59d")]}],
	"film_halation": ["Film Halation", 62, {"p0": ["Radius", 13, 1, 72, 1, " px"], "p1": ["Threshold", 0.65, 0, 1, 0.01, ""], "p2": ["Amount", 0.8, 0, 3, 0.05, ""], "light": ["Halo Tint", Color("#ff572e")]}],
	"film_wear": ["Film Wear", 63, {"p0": ["Dust", 0.55, 0, 1, 0.01, ""], "p1": ["Scratches", 0.40, 0, 1, 0.01, ""], "p2": ["Rate", 10, 0, 30, 1, " fps"]}],
	"light_leak": ["Light Leak", 64, {"p0": ["Amount", 0.62, 0, 1, 0.01, ""], "p1": ["Position", 0.25, 0, 1, 0.01, ""], "p2": ["Width", 0.4, 0.05, 1, 0.01, ""], "light": ["Tint", Color("#fd6431")]}],
	"exposure_flicker": ["Exposure Flicker", 65, {"p0": ["Amount", 0.28, 0, 1, 0.01, ""], "p1": ["Rate", 8, 0.5, 30, 0.5, " fps"]}],
	"gate_weave": ["Gate Weave", 66, {"p0": ["Amplitude", 5, 0, 32, 1, " px"], "p1": ["Rate", 12, 0.5, 30, 0.5, " fps"]}],
	"display_mask": ["Display Mask", 67, {"p0": ["Spacing", 5, 2, 24, 1, " px"], "p1": ["Mask Strength", 0.5, 0, 1, 0.01, ""], "p2": ["Mask", 0, ["Aperture Grille", "Shadow Mask", "Slot Mask", "LCD"]]}],
	"composite_video": ["Composite Video", 68, {"p0": ["Chroma Bleed", 6, 0, 24, 1, " px"], "p1": ["Artifacts", 0.45, 0, 1, 0.01, ""], "p2": ["Standard", 0, ["NTSC", "PAL"]]}],
	"interlacing": ["Interlacing", 69, {"p0": ["Line Size", 3, 1, 14, 1, " px"], "p1": ["Field Rate", 24, 0.5, 60, 0.5, " Hz"], "p2": ["Field Darkness", 0.7, 0, 1, 0.01, ""]}],
	"display_persistence": ["Display Persistence", 70, {"p0": ["Persistence", 0.65, 0, 0.95, 0.01, ""], "p1": ["History Rate", 16, 1, 30, 1, " Hz"], "p2": ["Spread", 1.5, 0, 12, 0.25, " px"]}],
	"block_glitch": ["Block Glitch", 71, {"p0": ["Block Size", 24, 4, 128, 1, " px"], "p1": ["Rate", 8, 0, 30, 1, " fps"], "p2": ["Displacement", 18, 0, 128, 1, " px"]}],
	"offset_stripes": ["Offset Stripes", 72, {"p0": ["Stripe Thickness", 9, 1, 96, 1, " px"], "p1": ["Offset", 15, 0, 128, 1, " px"], "p2": ["Rate", 12, 0, 30, 1, " fps"]}],
	"jpeg_artifacts": ["JPEG Artifacts", 73, {"p0": ["Quality", 0.22, 0, 1, 0.01, ""], "p1": ["Block Size", 12, 4, 64, 1, " px"]}],
	"pixel_stretch": ["Pixel Stretch", 74, {"p0": ["Position", 0.52, 0, 1, 0.01, ""], "p1": ["Width", 0.28, 0, 1, 0.01, ""], "p2": ["Direction", 0, ["Horizontal", "Vertical"]]}],
	"lens_warp": ["Lens Warp", 75, {"p0": ["Distortion", 0.36, -1, 1, 0.01, ""], "p1": ["Center X", 0.5, 0, 1, 0.01, ""], "p2": ["Center Y", 0.5, 0, 1, 0.01, ""]}],
	"twirl": ["Twirl", 76, {"p0": ["Angle", 95, -360, 360, 1, "°"], "p1": ["Center X", 0.5, 0, 1, 0.01, ""], "p2": ["Center Y", 0.5, 0, 1, 0.01, ""], "p3": ["Radius", 0.55, 0.05, 1.5, 0.01, ""]}],
	"kaleidoscope": ["Kaleidoscope", 77, {"p0": ["Sectors", 6, 2, 24, 1, ""], "p1": ["Rotation", 30, -180, 180, 1, "°"]}],
	"polar_remap": ["Polar Remap", 78, {"p0": ["Mapping", 0, ["Cartesian to Polar", "Polar to Cartesian"]]}],
	"perspective_warp": ["Perspective Warp", 79, {"p0": ["Horizontal Keystone", 0.2, -0.8, 0.8, 0.01, ""], "p1": ["Vertical Keystone", -0.12, -0.8, 0.8, 0.01, ""], "p2": ["Horizontal Skew", 0.12, -0.8, 0.8, 0.01, ""]}],
	"displacement_map": ["Displacement Map", 80, {"p0": ["Horizontal Offset", 8, -64, 64, 1, " px"], "p1": ["Vertical Offset", 8, -64, 64, 1, " px"], "p2": ["Glass Frequency", 22, 2, 100, 1, ""], "texture_a": ["Displacement Texture", null]}],
	"wind": ["Wind", 81, {"p0": ["Length", 25, 0, 128, 1, " px"], "p1": ["Angle", 0, -180, 180, 1, "°"], "p2": ["Amount", 0.6, 0, 1, 0.01, ""]}],
	"color_key": ["Color Key", 82, {"p0": ["Tolerance", 0.28, 0.01, 1, 0.01, ""], "p1": ["Softness", 0.1, 0.001, 0.5, 0.005, ""], "p2": ["Despill", 0.4, 0, 1, 0.01, ""], "dark": ["Key Color", Color("#39b647")]}],
	"alpha_clip": ["Alpha Clip", 83, {"p0": ["Threshold", 0.5, 0.01, 1, 0.01, ""], "p1": ["Softness", 0.06, 0.001, 0.5, 0.005, ""]}],
	"alpha_mask": ["Alpha Mask", 84, {"p0": ["Channel", 0, ["Alpha", "Red", "Luminance"]], "p1": ["Polarity", 0, ["Normal", "Inverted"]], "texture_a": ["Mask Texture", null]}],
	"dissolve": ["Dissolve", 85, {"p0": ["Progress", 0.35, 0, 1, 0.01, ""], "p1": ["Cell Size", 7, 1, 96, 1, " px"], "p2": ["Edge Width", 0.08, 0.001, 0.3, 0.005, ""], "p3": ["Pattern", 0, ["Noise", "Blocks", "Mask"]], "light": ["Edge Color", Color("#ff9639")], "texture_a": ["Mask Texture", null]}],
}

# Maximum sample offset in pixels. An unbounded warp requires the full stage.
static func sample_extent(filter: Dictionary) -> float:
	var reach: float = filter.parameters.get("p0", 0)
	match filter.id:
		"outline", "wave", "box_blur": return reach
		"pixelate": return reach * 0.5
		"vhs": return filter.parameters.p1 * 0.5
		"alpha_morphology", "edge_glow", "gaussian_blur", "lens_blur", "median_filter", "bilateral_filter", "bloom", "film_halation", "ink_bleed", "gate_weave", "wind":
			return reach
		"motion_blur", "mosaic_cells", "pixel_art_scaling": return reach * 0.5
		"drop_shadow": return reach + filter.parameters.p2
		"block_glitch", "display_persistence": return filter.parameters.p2
		"offset_stripes": return filter.parameters.p1
		"displacement_map": return maxf(absf(reach), absf(filter.parameters.p1))
		"radial_blur", "lens_flare", "lens_warp", "twirl", "kaleidoscope", "polar_remap", "perspective_warp", "pixel_stretch":
			return INF
	return 0.0

static func new_filter(id: String) -> Dictionary:
	var values := {}
	for key in FILTERS[id][2]:
		values[key] = FILTERS[id][2][key][1]
	return {"id": id, "strength": 100, "bypass": false, "parameters": values}

static func clean(blocks: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for block in blocks:
		if not block is Dictionary or not block.get("filters") is Array:
			continue
		var scope: Variant = block.get("scope")
		if scope == "cg":
			scope = "stage"
		if not SCOPES.has(scope):
			continue
		var filters: Array[Dictionary] = []
		for entry in block.filters:
			if not entry is Dictionary or not FILTERS.has(entry.get("id")):
				continue
			var filter := new_filter(entry.id)
			filter.strength = int(number(entry.get("strength"), 100, 0, 100))
			var bypass: Variant = entry.get("bypass", false)
			filter.bypass = bypass is bool and bypass
			var parameters: Variant = entry.get("parameters")
			if parameters is Dictionary:
				for key in filter.parameters:
					var field: Array = FILTERS[entry.id][2][key]
					var value: Variant = parameters.get(key)
					if field[1] is Color:
						if value is Color and Vector4(value.r, value.g, value.b, value.a).is_finite():
							filter.parameters[key] = value
					elif field[1] == null:
						if value is Texture2D:
							filter.parameters[key] = value
					elif field.size() == 3:
						filter.parameters[key] = int(number(value, field[1], 0, field[2].size() - 1))
					else:
						filter.parameters[key] = number(value, field[1], field[2], field[3])
			filters.append(filter)
		var cleaned := {"scope": scope, "filters": filters}
		if identifier(block.get("id")):
			cleaned["id"] = block.id
		if block.get("enabled_on_start") == false:
			cleaned["enabled_on_start"] = false
		result.append(cleaned)
	return result

static func identifier(value: Variant) -> bool:
	return value is String and value.is_valid_identifier()

static func block_ids(blocks: Array) -> PackedStringArray:
	var ids := PackedStringArray()
	for block in blocks:
		if block is Dictionary and identifier(block.get("id")):
			ids.append(block.id)
	return ids

static func block_error(blocks: Array) -> String:
	var ids := {}
	for block in blocks:
		var id: String = block.get("id", "")
		if id.is_empty():
			continue
		if not identifier(id):
			return "Use an identifier for each Script ID, such as night_vision."
		if ids.has(id):
			return "Duplicate Script ID: " + id
		ids[id] = true
	return ""

static func number(value: Variant, fallback: float, low: float, high: float) -> float:
	return clampf(value, low, high) if (value is float or value is int) and is_finite(value) else fallback

static func chains(blocks: Array, overrides := {}) -> Dictionary:
	var result := {}
	for block in clean(blocks):
		if not overrides.get(block.get("id", ""), block.get("enabled_on_start", true)):
			continue
		for filter in block.filters:
			if filter.strength > 0 and not filter.bypass:
				result.get_or_add(block.scope, []).append(filter)
	return result

static func material(filter: Dictionary, screen := false) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = preload("res://addons/rendot/presentation/visual_filters/screen.gdshader") if screen else preload("res://addons/rendot/presentation/visual_filters/surface.gdshader")
	apply_parameters(result, filter)
	return result

static func apply_parameters(material: ShaderMaterial, filter: Dictionary) -> void:
	material.set_shader_parameter("effect", FILTERS[filter.id][1])
	material.set_shader_parameter("strength", float(filter.strength) / 100.0)
	var parameters: Dictionary = filter.parameters
	material.set_shader_parameter("settings", Vector3(parameters.get("p0", 0), parameters.get("p1", 0), parameters.get("p2", 0)))
	material.set_shader_parameter("extra_settings", Vector3(parameters.get("p3", 0), parameters.get("p4", 0), parameters.get("p5", 0)))
	var texture: Texture2D = parameters.get("texture_a")
	material.set_shader_parameter("has_texture_a", texture != null)
	material.set_shader_parameter("texture_a", texture)
	for key in ["dark", "light", "middle_dark", "middle_light"]:
		if parameters.has(key):
			material.set_shader_parameter(key, parameters[key])
