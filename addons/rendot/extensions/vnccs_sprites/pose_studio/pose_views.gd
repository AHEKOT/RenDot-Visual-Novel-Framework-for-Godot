@tool
extends RefCounted
## Secondary views are for inspection only. Never put them in a saved snapshot.
const Stage = preload("stage.gd")
const Feedback = preload("pose_feedback.gd")
const Surface = preload("pose_surface.gd")
const References = preload("../references.gd")

static func pair(before: Image, after: Image) -> Image:
	var extent := before.get_size().max(after.get_size())
	var height := mini(1024,extent.y)
	var width := mini(1024,extent.x)
	var image := Image.create_empty(2*width+4,height,false,Image.FORMAT_RGBA8)
	image.fill(Color("353a43"))
	var x := 0
	for frame: Image in [before,after]:
		var copy := frame.duplicate() as Image
		var factor := minf(float(width)/copy.get_width(),float(height)/copy.get_height())
		copy.resize(maxi(1,roundi(copy.get_width()*factor)),maxi(1,roundi(copy.get_height()*factor)),Image.INTERPOLATE_LANCZOS)
		copy.convert(Image.FORMAT_RGBA8)
		image.blit_rect(copy,Rect2i(Vector2i.ZERO,copy.get_size()),Vector2i(x,0)+(Vector2i(width,height)-copy.get_size())/2)
		x += width+4
	return image

static func render(stage: Stage, surface: Surface, request: Variant, result: Dictionary, original := {}, primary: Image = null) -> String:
	if not request is Array or request.size() > 5: return "Use at most five review views."
	var names := []
	for name in request:
		if name not in ["angle","left_hand","right_hand","profile","back"] or name in names:
			return "Use unique angle, left_hand, right_hand, profile or back views."
		names.append(name)
	if names.is_empty() and original.is_empty(): return ""
	var base := stage.snapshot(stage.rig.params)
	var ambient := stage.backdrop.ambient_light_color
	var frames := []
	var extras := []
	if not original.is_empty():
		stage.restore_pose(original)
		var old := await stage.capture()
		stage.restore_pose(base)
		if old == null: return "Could not render the original frame."
		var paired := pair(old,primary)
		frames.append({"view":"before_after","size":[paired.get_width(),paired.get_height()],
			"paired":true, "preview_file":References.resolve(References.store(paired))})
		extras.append(paired.save_png_to_buffer())
	for name in names:
		stage.restore_pose(base)
		var hand: bool = name in ["left_hand","right_hand"]
		var yaw := 32.0 if name == "angle" else (90.0 if name == "profile" else 180.0)
		if hand:
			var side := "l" if name == "left_hand" else "r"
			var center := stage.rig.point("middle_01_" + side)
			stage.center = stage.rig.transform * center
			stage.output = Vector2i(384,384)
			stage.zoom = 1.0
			var span := center.distance_to(stage.rig.point("hand_" + side))
			stage.zoom = clampf(stage.half_frame().y / maxf(0.1,1.65 * span * stage.rig.basis.get_scale().length()/sqrt(3.0)),0.25,20)
			yaw = 28.0 if side == "l" else -28.0
		else:
			stage.output = Vector2i(400,800)
		stage.lens.yaw += yaw
		stage.backdrop.ambient_light_color = Color("ababab") if yaw >= 90 else Color("898989")
		if not hand: stage.auto_frame()
		var image := await stage.capture()
		if image == null or not image.get_used_rect().has_area():
			stage.restore_pose(base)
			stage.backdrop.ambient_light_color = ambient
			return "Review view could not be rendered."
		if hand and not original.is_empty():
			stage.rig.restore(original.pose)
			# Follow the other hand position at identical magnification and orientation.
			var focus := "middle_01_l" if name == "left_hand" else "middle_01_r"
			stage.center = stage.rig.transform * stage.rig.point(focus)
			var prior := await stage.capture()
			stage.rig.restore(base.pose)
			if prior == null: return "Could not render the original hand."
			image = pair(prior,image)
		frames.append({"view":name,"size":[image.get_width(),image.get_height()],"relative_yaw":yaw,"paired":hand and not original.is_empty()})
		if hand and not original.is_empty(): frames.back().preview_file = References.resolve(References.store(image))
		extras.append(image.save_png_to_buffer())
	stage.restore_pose(base)
	stage.backdrop.ambient_light_color = ambient
	result.review_views = frames
	result.review_png = extras
	return ""
