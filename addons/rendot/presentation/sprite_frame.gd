@tool
extends RefCounted
## Geometry for the pose editor and import preview. Published textures stand alone.

static func valid(data: Dictionary) -> bool:
	for key in ["canvas","origin","foot","correction"]:
		var a = data.get(key)
		if not a is Array or a.size() != (3 if key == "correction" else 2): return false
		for n in a:
			if not (n is int or n is float) or not is_finite(n) or absf(n)>32768: return false
	for key in ["height","standing"]:
		var n = data.get(key)
		if not (n is int or n is float) or not is_finite(n) or n <= 0.0001 or n > 32768: return false
	return data.canvas[0] > 0 and data.canvas[1] > 0 and data.correction[0] >= 0.98 and data.correction[0] <= 1.02

static func canvas(data: Dictionary) -> Vector2:
	return Vector2(data.canvas[0],data.canvas[1])

static func origin(data: Dictionary) -> Vector2:
	return Vector2(data.origin[0],data.origin[1])

static func rectangle(data: Dictionary, pixels: Vector2) -> Rect2:
	var correction: Array = data.correction
	var foot := Vector2(data.foot[0],data.foot[1])*float(correction[0])+Vector2(correction[1],correction[2])
	var extent: Vector2 = pixels * (float(data.height)/(pixels.y*data.standing*correction[0]))
	return Rect2(origin(data)-foot*extent,extent)
