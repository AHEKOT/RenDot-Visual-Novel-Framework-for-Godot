@tool
extends RefCounted
## A side uses the entire portrait for each expression, including the shoulders.
const PORTRAIT_PROMPT := "Draw a centered head-and-shoulders portrait of this character with a neutral expression. Keep the same identity, hair, clothing and art style. Show the entire head and hair with clear space above and on both sides. Include the neck, both shoulders and upper chest."
# VNCCS Emotion Studio's default QI2 expression template.
const EMOTION_PROMPT := """Upscale face image.
Make character's face emotion %s
Change only face. Keep original neck colour, clothes and hairs
keep character's clothes"""

static func suitable(image: Image) -> bool:
	if image == null or image.is_empty(): return false
	# Measure a small copy. Ignore isolated specks and keep the source untouched.
	var sample := image.duplicate() as Image
	var size := image.get_size()
	var scale := minf(1.0, 256.0 / maxi(size.x, size.y))
	var width := roundi(size.x * scale)
	var height := roundi(size.y * scale)
	if width < 16 or height < 16: return false
	if scale < 1.0: sample.resize(width, height, Image.INTERPOLATE_BILINEAR)
	var background := sample.get_pixel(0, 0)
	var alpha := background.a < 0.5
	var rows := PackedVector2Array()
	for y in height:
		var left := width
		var right := 0
		var count := 0
		for x in width:
			var pixel := sample.get_pixel(x, y)
			if alpha:
				if pixel.a < 0.5: continue
			elif maxf(absf(pixel.r - background.r), maxf(absf(pixel.g - background.g), absf(pixel.b - background.b))) < 0.12:
				continue
			left = mini(left, x)
			right = x + 1
			count += 1
		if count < 2: continue
		if y == 0: return false
		rows.append(Vector2(left, right))
	var n := rows.size()
	if n < height * 0.55: return false
	# The head must clear the edges. Shoulders can extend to the canvas sides.
	var head := 0.0
	for i in int(n * 0.67):
		var span := rows[i]
		if span.x == 0 or span.y == width: return false
		head = maxf(head, span.y - span.x)
	if head < 0.30 * n or head > 1.25 * n: return false
	# Look for a sustained flare on both sides below the head or hair.
	var shoulders := Vector2.ZERO
	var start := int(n * 0.88)
	for i in range(start, n): shoulders += rows[i]
	shoulders /= n - start
	if shoulders.y - shoulders.x < maxf(0.52 * n, head * 0.8): return false
	var flare := 0
	for i in range(int(n * 0.48), start):
		var neck := rows[i]
		if neck.x - shoulders.x > head * 0.045 and shoulders.y - neck.y > head * 0.045:
			flare += 1
			if flare >= n * 0.035: return true
		else: flare = 0
	return false
