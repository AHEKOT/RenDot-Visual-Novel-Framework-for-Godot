@tool
extends RefCounted
## Fit the finished, skinned performance. This code never edits a bone.
const Feedback = preload("pose_feedback.gd")
const Surface = preload("pose_surface.gd")
const Stage = preload("stage.gd")
const Alignment = preload("../sprite_alignment.gd")
const MARGINS := ["margin_left","margin_top","margin_right","margin_bottom"]
const KEYS := ["auto_frame","width","height","megapixels","allow_widen","reason","zoom","offset_x","offset_y"]
const STAGE_KEYS := ["logical_width","logical_height","standing_height","anchor_x","floor_y"]
const BASE := Vector2i(640,1536)
var view: Feedback
var stage: Stage
var settings := {}
var policy := {}
var report := {}
var points := PackedVector3Array()

func _init(camera: Feedback) -> void:
	view = camera
	stage = camera.stage

static func validate(options: Variant, author := false) -> String:
	if not options is Dictionary: return "Expected a frame object."
	for key in options:
		var value = options[key]
		if key in ["allow_widen","auto_frame"]:
			if not value is bool: return "Expected a boolean camera switch."
		elif key == "reason":
			if not value is String or value.strip_edges().is_empty() or value.length() > 400: return "Give a specific reason for changing the aspect ratio."
		elif not Surface.number(value) or not is_finite(value): return "Frame controls must be finite numbers."
		elif key in ["width","height"]:
			if value < 64 or value > 4096 or value != int(value) or int(value) % 8 != 0: return "Use dimensions from 64 to 4096 in steps of eight."
		elif key in MARGINS:
			if value < 0 or value >= 1: return "Margins are fractions of the output."
		elif key == "megapixels":
			if value < 1 or value > 4: return "Use 1 to 4 megapixels."
		elif key == "zoom":
			if value < 0.1 or value > 7: return "Use zoom from 0.1 to 7."
		elif key in ["offset_x","offset_y"]:
			if absf(value) > 4096: return "Invalid camera offset."
		elif author and key in STAGE_KEYS:
			if value < 0 or value > 32768 or (value == 0 and key not in ["anchor_x","floor_y"]): return "Invalid logical sprite dimensions."
		else: return "Unknown frame setting: " + str(key)
	if options.has("width") != options.has("height"): return "Specify width and height together."
	return ""

static func budget_size(aspect: float, pixels: float) -> Vector2i:
	# Round down to the smallest practical width that fits the requested ratio.
	var h := clampi(floori(sqrt(pixels / aspect) / 8.0) * 8,64,4096)
	var w := clampi(ceili(aspect*h/8.0)*8,64,4096)
	while w*h > pixels and h > 64:
		h -= 8
		w = clampi(ceili(aspect*h/8.0)*8,64,4096)
	return Vector2i(w,h)

func collect() -> String:
	view.mesh.bake()
	points.clear()
	for i in view.mesh.points.size():
		if view.mesh.drivers[i] < 0: continue
		var p := view.basis.transposed() * (stage.rig.transform * view.mesh.points[i] - view.eye)
		if p.z >= -stage.camera.near: return "The mannequin crosses the camera plane. Move the camera back."
		points.append(Vector3(p.x,-p.y,-view.focal / p.z))
	return "" if not points.is_empty() else "No visible mannequin geometry."

func bounds_at(offset: Vector2) -> Rect2:
	var lo := Vector2(INF,INF)
	var hi := -lo
	for p in points:
		var pos := (Vector2(p.x,p.y)-offset)*p.z
		lo = lo.min(pos)
		hi = hi.max(pos)
	return Rect2(lo,hi-lo)

func fit(size: Vector2i, reserve: Rect2) -> Dictionary:
	var canvas := Vector2(size)
	var usable := reserve.size * canvas
	var shift := (reserve.get_center() - Vector2(0.5,0.5)) * canvas
	var offset := Vector2.ZERO
	var scale := 1.0
	for step in 6:
		var box := bounds_at(offset)
		scale = minf(usable.x/box.size.x,usable.y/box.size.y)
		var delta := box.get_center() - shift/scale
		if delta.length()*scale < 0.02: break
		offset += delta
	var exact := bounds_at(offset)
	scale = minf(usable.x/exact.size.x,usable.y/exact.size.y)
	return {"offset":offset, "scale":scale, "aspect":exact.size.aspect()*reserve.size.y/reserve.size.x}

func arrange(request: Variant, author: Variant, active: bool) -> String:
	var error := validate(author,true)
	if not error.is_empty(): return error
	error = validate(request)
	if not error.is_empty(): return error
	policy = author.duplicate()
	for key in request:
		if policy.has(key) and request[key] != policy[key]: return "The author fixed " + key + ". Use the character frame settings."
	settings = request.merged(policy,true)
	var m := []
	for key in MARGINS: m.append(float(settings.get(key,0.04 if active and settings.get("auto_frame",true) else 0.0)))
	var usable := Rect2(m[0],m[1],1.0-m[0]-m[2],1.0-m[1]-m[3])
	if usable.size.x < 0.05 or usable.size.y < 0.05: return "The margins leave too little usable space."
	error = collect()
	if not error.is_empty(): return error
	var base := Vector2i(policy.width,policy.height) if policy.has("width") else BASE
	var desired := Vector2i(settings.width,settings.height) if settings.has("width") else base
	var auto: bool = settings.get("auto_frame",true)
	var budget := float(base.x*base.y)
	if settings.has("megapixels"): budget = settings.megapixels*1048576.0
	var baseline := fit(base,usable)
	var ratio := maxf(Vector2(base).aspect(),baseline.aspect)
	var candidate := budget_size(ratio,budget) if ratio > Vector2(base).aspect() else base
	var gain := 1.0
	var benefit := false
	if candidate != base:
		var proposed := fit(candidate,usable)
		gain = proposed.scale / baseline.scale * sqrt(float(base.x*base.y)/(candidate.x*candidate.y))
		# Require at least one additional capture-grid step across the standing figure.
		benefit = (gain-1.0)*baseline.scale*stage.rig.bounds.size.y >= 8.0
	var can_widen: bool = settings.get("allow_widen",false) and settings.has("reason") and not policy.has("width")
	if active:
		if not settings.has("width"):
			desired = base if auto else stage.output
			if auto and can_widen and benefit: desired = candidate
		if Vector2(desired).aspect() > Vector2(base).aspect()+0.00001 and (auto or settings.has("width")):
			if not can_widen: return "Widening needs author permission and a reason tied to this pose or costume."
			var chosen := fit(desired,usable)
			var improvement: float = chosen.scale / baseline.scale * sqrt(float(base.x*base.y)/(desired.x*desired.y))
			if (improvement-1.0)*baseline.scale*stage.rig.bounds.size.y < 8.0 or desired.x > ceili(baseline.aspect*desired.y/8.0)*8:
				return "The wider frame wastes detail. Keep the default aspect or specify the necessary costume margins."
		stage.output = desired
		var offset := Vector2.ZERO
		if auto:
			var adjusted := fit(desired,usable)
			offset = adjusted.offset
			stage.zoom = clampf(adjusted.scale * 2.0 * view.focal * tan(deg_to_rad(stage.lens.fov)*0.5)/desired.y,0.1,7.0)
		if settings.has("zoom"): stage.zoom = settings.zoom
		offset -= Vector2(settings.get("offset_x",0),settings.get("offset_y",0)) * (2.0*stage.half_frame().y/desired.y)
		stage.center += view.basis * Vector3(offset.x,-offset.y,0)
		view.view({})
		error = collect()
		if not error.is_empty(): return error
	var px_scale := view.pixels.y / (2.0*view.half.y)
	var effective: float = px_scale / baseline.scale * sqrt(float(base.x*base.y)/(stage.output.x*stage.output.y))
	if active and not policy.has("width") and Vector2(desired).aspect() > Vector2(base).aspect()+0.00001 and (auto or settings.has("width")) and effective <= 1.0:
		return "This zoom removes the detail gain. Keep the portrait or refit the camera."
	var rect := bounds_at(Vector2.ZERO)
	rect = Rect2(rect.position*px_scale+view.pixels*0.5,rect.size*px_scale)
	var remaining := view.pixels-rect.end
	var safe := Rect2(usable.position*view.pixels,usable.size*view.pixels).grow(0.5).encloses(rect)
	var cut := not Rect2(Vector2.ZERO,view.pixels).grow(0.5).encloses(rect)
	report = {"width":stage.output.x,"height":stage.output.y,"bounds_px":[rect.position.x,rect.position.y,rect.end.x,rect.end.y],
		"margins_px":[rect.position.x,rect.position.y,remaining.x,remaining.y],"fill_x":rect.size.x/view.pixels.x,
		"fill_y":rect.size.y/view.pixels.y,"clipped":cut,"margins_met":safe,"reason":settings.get("reason",""),
		"recommended_size":[base.x,base.y],"detail_gain":gain,"author":policy,"zoom":stage.zoom,
		"widened":Vector2(stage.output).aspect() > Vector2(BASE).aspect()+0.00001}
	report.relative_detail = effective
	report.width_limited = ratio > Vector2(base).aspect()+0.00001
	if can_widen and benefit and auto: report.recommended_size = [candidate.x,candidate.y]
	if settings.has("megapixels"): report.megapixels = settings.megapixels
	return ""

func registration() -> Dictionary:
	var rig := stage.rig
	var foot := Vector3(rig.joints.pelvis.x,rig.bounds.position.y,rig.joints.pelvis.z)
	var floor_px = view.project(foot).px
	if floor_px == null: return {}
	var z := (view.basis.transposed()*(rig.transform*foot-view.eye)).z
	var standing := rig.bounds.size.y*rig.basis.y.length()*view.pixels.y*view.focal/(-2.0*z*view.half.y)
	var w := float(policy.get("logical_width",BASE.x))
	var h := float(policy.get("logical_height",BASE.y))
	var anchors := {}
	for key in ["head","upperarm_l","upperarm_r","pelvis","calf_l","calf_r","foot_l","foot_r"]:
		var xy = view.project(rig.point(key)).px
		if xy == null: return {}
		anchors[key] = [xy[0]/view.pixels.x,xy[1]/view.pixels.y]
	return {"canvas":[w,h],"origin":[policy.get("anchor_x",0.5*w),policy.get("floor_y",0.95*h)],
		"height":policy.get("standing_height",0.9*h),"foot":[floor_px[0]/view.pixels.x,floor_px[1]/view.pixels.y],
		"standing":standing/view.pixels.y,"aspect":view.pixels.aspect(),"landmarks":anchors,
		"size":[stage.output.x,stage.output.y],"reason":settings.get("reason",""),"megapixels":settings.get("megapixels",0.0)}

func measure(image: Image) -> Dictionary:
	var data := registration()
	if data.is_empty(): return {}
	var signature := Alignment.signature(image)
	data.profile = signature.rows
	report.silhouette_fill = signature.fill
	report.registration = data.duplicate()
	report.registration.erase("profile")
	var parts := {}
	for key in ["head","hand_l","hand_r"]:
		var area := Rect2()
		var first := true
		for bone: int in view.mesh.by_bone:
			var name := String(stage.rig.get_bone_name(bone))
			if name != key and not (key != "head" and name.ends_with("_"+key.right(1)) and "_0" in name): continue
			for idx: int in view.mesh.by_bone[bone]:
				var xy = view.project(view.mesh.points[idx]).px
				if xy == null: continue
				var p := Vector2(xy[0],xy[1])
				area = Rect2(p,Vector2.ZERO) if first else area.expand(p)
				first = false
		parts[key] = [roundi(area.size.x),roundi(area.size.y)]
	report.parts_px = parts
	return data

static func manual(target: Stage, source: Dictionary, image: Image) -> Dictionary:
	var camera := Feedback.new(Surface.new(target.rig),target)
	camera.view({})
	var capture := new(camera)
	if not validate(source.get("frame_policy",{}),true).is_empty(): return {}
	capture.policy = source.get("frame_policy",{})
	capture.settings = capture.policy
	camera.mesh.bake()
	return capture.measure(image)
