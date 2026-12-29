@tool
extends FoldableContainer

const Snapshots = preload("references.gd")
const Batch = preload("batch.gd")
const Art = preload("mcp_art.gd")
const Output = preload("sprite_replacement.gd")
const Worlds = preload("../../runtime/world_catalog.gd")
const Images = preload("../../presentation/embedded_image.gd")
const MAX_SUBJECTS := 14
var page
var items := []
var rows: VBoxContainer
var slots: Array[Label] = []

func setup(owner_page: Control) -> void:
	page = owner_page
	title = "References"
	folded = true
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_theme_font_size_override("font_size", page.px(13))
	var content: VBoxContainer = page.column(self)
	rows = page.column(content)
	page.action(content, "Add Reference", choose_file)

func directory() -> String:
	return Worlds.path_for(page.game).get_base_dir().path_join(".scene_references")

func path_for(item: Dictionary) -> String:
	var path := Snapshots.resolve(item.id, directory())
	return path if Output.safe_directory(path) else ""

func slot(index: int) -> String:
	return "image%d" % (2 + page.shot.cast.size() + index)

func renumber() -> void:
	for i in slots.size(): slots[i].text = slot(i)

func restore(saved: Array) -> void:
	items = saved.duplicate(true)
	rebuild()

func rebuild() -> void:
	title = "References" if items.is_empty() else "References (%d)" % items.size()
	page.clear(rows)
	slots.clear()
	for i in items.size():
		var item: Dictionary = items[i]
		var line: HBoxContainer = page.row(rows)
		var picture := TextureRect.new()
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.custom_minimum_size = Vector2.ONE * page.px(76)
		var path := path_for(item)
		var image := Batch.read_source_image(path) if not path.is_empty() else null
		if image:
			var ratio := minf(1.0, 192.0 / maxi(image.get_width(), image.get_height()))
			image.resize(maxi(1, roundi(image.get_width()*ratio)), maxi(1, roundi(image.get_height()*ratio)))
			picture.texture = ImageTexture.create_from_image(image)
		line.add_child(picture)
		slots.append(page.text(line, slot(i), 13, true))
		if not image: page.text(line, "Missing image", 13)
		page.action(line, "Remove", remove_at.bind(i))

func choose_file() -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Images"])
	add_child(dialog)
	dialog.file_selected.connect(func(path: String): page.message(add_file(path)))
	dialog.visibility_changed.connect(func():
		if not dialog.visible: dialog.queue_free())
	dialog.popup_centered_ratio(0.7)

func add_file(path: String) -> String:
	if path.get_extension().to_lower() not in ["png","jpg","jpeg","webp"]: return "Choose a PNG, JPEG or WebP image."
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > 16 * 1024 * 1024: return "Choose a readable image up to 16 MiB."
	return add_image(Images.image_from_bytes(file.get_buffer(file.get_length()), path))

func add_image(image: Image) -> String:
	if page.working or page.result.visible or not page.shot.draft: return "Open a scene draft first."
	if items.size() + page.shot.cast.size() >= MAX_SUBJECTS: return "Use up to 14 characters and extra references combined."
	if not image or image.is_empty(): return "Cannot read this reference image."
	var root := directory()
	if not Output.safe_directory(root.path_join("image.png")): return "Cannot store references in this project."
	var id := Snapshots.store(image, root)
	if id.is_empty(): return "Cannot save this reference image."
	items.append({"id":id})
	rebuild()
	page.update_actions()
	return ""

func remove_at(index: int) -> void:
	if page.working or page.result.visible: return
	items.remove_at(index)
	rebuild()
	page.update_actions()

func records() -> Array:
	var result := []
	for i in items.size():
		result.append({"index":i, "image":slot(i), "available":not path_for(items[i]).is_empty()})
	return result

func route(args: Dictionary) -> Dictionary:
	var issue := ""
	var index := Batch.index_argument(args.get("index", -1))
	if args.action in ["preview","remove"] and (index < 0 or index >= items.size()):
		return {"error":"Choose a reference index from list."}
	match args.action:
		"list": pass
		"preview":
			return Art.preview(slot(index), path_for(items[index]), "reference").merged({"reference":records()[index]})
		"add":
			if args.has("path") == args.has("png_base64"): return {"error":"Supply either path or png_base64."}
			if args.has("path"):
				var path: String = args.path
				if not Output.safe_directory(path) or not FileAccess.file_exists(path):
					return {"error":"Use a regular image file under res://."}
				issue = add_file(path)
			else:
				if args.png_base64.length() > 960000: return {"error":"Use a project path for images above 960000 base64 characters."}
				var bytes := Marshalls.base64_to_raw(args.png_base64)
				issue = add_image(Images.image_from_bytes(bytes, "reference.png"))
		"remove": remove_at(index)
		_: return {"error":"Unknown reference action."}
	if not issue.is_empty(): return {"error":issue}
	return {"references":records()}
