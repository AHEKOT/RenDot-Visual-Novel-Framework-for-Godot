@tool
extends RefCounted
## Conservative registration against the actual control silhouette. Coordinates are
## fractions of the full image. A different pose or outfit must not set scale.
const N := 160
const Placement = preload("res://addons/rendot/presentation/sprite_frame.gd")

static func signature(image: Image) -> Dictionary:
	var sample := image.duplicate() as Image
	sample.resize(N,N,Image.INTERPOLATE_BILINEAR)
	var rows := []
	var count := 0
	for y in N:
		var l := N
		var r := -1
		for x in N:
			if sample.get_pixel(x,y).a < 0.5: continue
			count += 1
			l = mini(l,x)
			r = maxi(r,x)
		rows.append([l,r+1])
	return {"rows":rows,"fill":float(count)/(N*N)}

static func landmarks_agree(source: Array, target: Array, markers: Dictionary, scale: float, delta: Vector2) -> bool:
	for name in ["head","upperarm_l","upperarm_r","pelvis","calf_l","calf_r","foot_l","foot_r"]:
		var p: Array = markers.get(name,[])
		if p.size() != 2: return false
		var x: float = p[0]*N
		var y := roundi(p[1]*N)
		var v := roundi(y*scale + delta.y)
		if mini(y,v) < 0 or maxi(y,v) >= N: return false
		if x < source[y][0]-1 or x > source[y][1]+1: return false
		if x*scale+delta.x < target[v][0]-1 or x*scale+delta.x > target[v][1]+1: return false
		if absf(source[y][0]*scale+delta.x-target[v][0]) > 3.0 or absf(source[y][1]*scale+delta.x-target[v][1]) > 3.0: return false
	return true

static func compare(source: Array, target: Array, scale: float, delta: Vector2) -> float:
	var intersection := 0.0
	var total := 0.0
	for v in N:
		var y := roundi((v-delta.y)/scale)
		var row: Array = target[v]
		total += maxf(0,row[1]-row[0])
		if y < 0 or y >= N or source[y][1] <= source[y][0]: continue
		var left: float = source[y][0]*scale+delta.x
		var right: float = source[y][1]*scale+delta.x
		total += right-left
		intersection += maxf(0,minf(right,row[1])-maxf(left,row[0]))
	return 2.0*intersection/maxf(total,1.0)

static func resolve(control: Dictionary, image: Image) -> Dictionary:
	if control.is_empty(): return {}
	var result := control.duplicate(true)
	var source: Array = result.get("profile",[])
	result.erase("profile")
	result.status = "review"
	result.correction = [1.0,0.0,0.0]
	if source.size() != N or not image.detect_alpha() or absf(Vector2(image.get_size()).aspect()/control.aspect-1.0)>0.025: return result
	var sample := signature(image)
	var target: Array = sample.rows
	if sample.fill < 0.01 or sample.fill > 0.95: return result
	for y in N:
		if target[y][1] > target[y][0] and (y == 0 or y == N-1 or target[y][0] == 0 or target[y][1] == N): return result
	var best := compare(source,target,1.0,Vector2.ZERO)
	var base := best
	var scale := 1.0
	var shift := Vector2.ZERO
	# Fit an isotropic adjustment only. Small ambiguous gains keep the camera transform.
	for k: int in [-2,-1,0,1,2]:
		var s := 1.0 + k * 0.01
		for x in range(-3,4):
			for y in range(-3,4):
				var offset := Vector2(x,y)+Vector2.ONE*(0.5*N*(1.0-s))
				var score := compare(source,target,s,offset)
				if score > best:
					best = score
					scale = s
					shift = offset
	result.match_score = best
	if best < 0.97 or not landmarks_agree(source,target,control.landmarks,scale,shift): return result
	if best-base < 0.012:
		if base >= 0.97 and landmarks_agree(source,target,control.landmarks,1.0,Vector2.ZERO): result.status = "camera"
		return result
	result.correction = [scale,shift.x/N,shift.y/N]
	result.status = "aligned"
	return result

# Ignore faint cutout noise. Retain row spans so that a different gesture
# cannot set the scale just by changing the outside bounds of the silhouette.
static func measure(image: Image) -> Dictionary:
	var size := image.get_size()
	var raw := {"size": size}
	if image.detect_alpha() == Image.ALPHA_NONE: return raw
	if image.get_format() != Image.FORMAT_RGBA8:
		image = image.duplicate()
		image.convert(Image.FORMAT_RGBA8)
	var rgba := image.get_data()
	var spans := PackedVector2Array()
	spans.resize(size.y)
	var bounds := Rect2i()
	for y in size.y:
		var start := y * size.x * 4 + 3
		var left := 0
		while left < size.x and rgba[start + left * 4] < 128: left += 1
		if left == size.x: continue
		var right := size.x
		while rgba[start + (right - 1) * 4] < 128: right -= 1
		var line := Rect2i(left, y, right - left, 1)
		if not bounds.has_area(): bounds = line
		bounds = bounds.merge(line)
		spans[y] = Vector2(left, right)
	if bounds.has_area():
		raw.bounds = bounds
		raw.spans = spans.slice(bounds.position.y, bounds.end.y)
	return raw

static func row_at(body: Dictionary, fraction: float) -> Vector2:
	var spans: PackedVector2Array = body.spans
	return spans[mini(int(fraction * spans.size()), spans.size() - 1)]

static func matching_pose(source: Dictionary, target: Dictionary) -> Rect2:
	var scale: float = float(target.bounds.size.y) / source.bounds.size.y
	var shifts := PackedFloat32Array()
	for i in N:
		var a := row_at(source, (i + 0.5) / N) * scale
		var b := row_at(target, (i + 0.5) / N)
		if a.y > a.x and b.y > b.x: shifts.append((b.x + b.y - a.x - a.y) * 0.5)
	if shifts.size() < N * 0.8: return Rect2()
	shifts.sort()
	var dx := shifts[shifts.size() >> 1]
	var overlap := 0.0
	var total := 0.0
	for i in N:
		var a := row_at(source, (i + 0.5) / N) * scale + Vector2.ONE * dx
		var b := row_at(target, (i + 0.5) / N)
		overlap += maxf(0.0, minf(a.y, b.y) - maxf(a.x, b.x))
		total += a.y - a.x + b.y - b.x
	if 2.0 * overlap < 0.94 * total: return Rect2()
	var dy: float = target.bounds.end.y - source.bounds.end.y * scale
	return Rect2(Vector2(dx, dy), Vector2(source.size) * scale)

# The old PNG defines the stage canvas. Pose Studio's camera dimensions are
# capture units only. For changed poses use its standing projection and floor.
static func layout(source: Dictionary, target: Dictionary, pose: Dictionary, replacing: bool) -> Dictionary:
	var size: Vector2i = source.size
	var canvas: Vector2i = target.get("size", size)
	var rect := Rect2(Vector2.ZERO, Vector2(size))
	if target.is_empty(): return {"canvas": size, "rect": Rect2i(rect)}
	var measured := source.has("bounds") and target.has("bounds")
	var matched := matching_pose(source, target) if measured and (replacing or pose.is_empty()) else Rect2()
	if matched.has_area():
		rect = matched
	elif measured and Placement.valid(pose):
		var frame := pose.duplicate()
		frame.height = target.bounds.size.y
		frame.origin = [canvas.x * 0.5, target.bounds.end.y]
		# A new gesture can defeat silhouette matching. For a standing replacement,
		# keep the old headroom and floor despite small deviations from the rig.
		# Larger differences (crouching or reaching overhead) need the projection.
		var standing: float = size.y * frame.standing * frame.correction[0]
		var upright := replacing and absf(source.bounds.size.y - standing) <= standing * 0.05
		if upright: frame.height *= standing / source.bounds.size.y
		rect = Placement.rectangle(frame, size)
		# Shoes can extend a little below the projected mannequin's floor.
		var floor_error: float = target.bounds.end.y - (rect.position.y + source.bounds.end.y * rect.size.y / size.y)
		if upright or absf(floor_error) <= rect.size.y * 0.03: rect.position.y += floor_error
	else:
		# Without a mannequin the old full-body cutout defines the scale.
		var scale := float(canvas.y) / size.y
		if measured and replacing: scale = float(target.bounds.size.y) / source.bounds.size.y
		rect.size *= scale
		rect.position.x = (canvas.x - rect.size.x) * 0.5
		if measured: rect.position.y = target.bounds.end.y - source.bounds.end.y * rect.size.y / size.y
	if not rect.is_finite() or rect.size.x > 16384 or rect.size.y > 16384 or rect.size.x < 0.5 or rect.size.y < 0.5:
		return {"error": "The aligned sprite is too large or too small."}
	var pixels := Rect2i(rect.position.round(), rect.size.round())
	var shift := Vector2i.ZERO
	if measured:
		var factor := Vector2(pixels.size) / Vector2(size)
		# A fractional placement can be a whole number of source pixels. Apply
		# that remainder before downsampling to avoid drift on repeated imports.
		if factor.y < 1.0:
			shift = Vector2i(((rect.position - Vector2(pixels.position)) / factor).round())
			shift = shift.clamp(-source.bounds.position, size - source.bounds.end)
		var first := Vector2(pixels.position) + Vector2(source.bounds.position + shift) * factor
		var last := Vector2(pixels.position) + Vector2(source.bounds.end + shift) * factor
		var extra := ceili(maxf(-first.x, last.x - canvas.x) - 0.001)
		if extra > 0:
			# Use free space on the other side before rejecting a replacement.
			var margin := mini(ceili(size.x * 0.01), maxi(0, floori((canvas.x - last.x + first.x) / 2)))
			var lo := ceili(margin - first.x)
			var hi := floori(canvas.x - margin - last.x)
			if lo <= hi:
				pixels.position.x += clampi(0, lo, hi)
			elif replacing:
				return {"error": "The new pose extends beyond the original sprite width. Check the framing."}
			else:
				canvas.x += 2 * extra
				pixels.position.x += extra
		if first.y < -0.5 or last.y > canvas.y + 0.5:
			return {"error": "The new pose extends beyond the original sprite height. Check the framing."}
	if canvas.x > 16384 or canvas.y > 16384: return {"error": "The aligned sprite canvas is too large."}
	return {"canvas": canvas, "rect": pixels, "shift": shift}

static func bake(image: Image, plan: Dictionary) -> Image:
	var rect: Rect2i = plan.rect
	var size: Vector2i = plan.canvas
	if size == image.get_size() and rect == Rect2i(Vector2i.ZERO, size): return image
	if image.get_format() != Image.FORMAT_RGBA8: image.convert(Image.FORMAT_RGBA8)
	var shift: Vector2i = plan.get("shift", Vector2i.ZERO)
	if shift != Vector2i.ZERO:
		var shifted := Image.create_empty(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
		shifted.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), shift)
		image = shifted
	if rect.size != image.get_size():
		image.fix_alpha_edges()
		image.resize(rect.size.x, rect.size.y, Image.INTERPOLATE_LANCZOS)
	var result := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	result.blit_rect(image, Rect2i(Vector2i.ZERO, rect.size), rect.position)
	return result
