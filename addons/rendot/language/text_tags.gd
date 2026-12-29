@tool
extends RefCounted
## Text utilities operate on source markup, before RichTextLabel rendering.
const PARAMETERS := {
	"text.check_tags": ["s", "check_unclosed"],
	"text.filter_tags": ["s", "allow", "deny"],
	"text.transform": ["s", "function"]
}
const PAIRED := ["", "alpha", "alt", "art", "axis", "instance", "feature", "b", "i", "u", "a", "plain", "font", "color", "outlinecolor", "size", "noalt", "s", "shader", "rt", "rb", "k", "cps"]
const SINGLE := ["done", "image", "p", "w", "fast", "nw", "space", "vspace"]
const CONVERSIONS := ["upper", "lower", "capitalize", "strip"]

static func shape_error(name: String, count: int, keys: Array) -> String:
	var names: Array = PARAMETERS[name]
	if count > names.size() or keys.any(func(key): return names.find(key) < count) or count == 0 and "s" not in keys or name == "text.transform" and count < 2 and "function" not in keys:
		return "Use " + name + "(" + ", ".join(names) + ")."
	return ""

static func options(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var values := kwargs.duplicate()
	for i in args.size(): values[PARAMETERS[name][i]] = args[i]
	return values

static func value_error(name: String, args: Array, kwargs: Dictionary) -> String:
	var values := options(name, args, kwargs)
	if not values.get("check_unclosed", false) is bool: return "check_unclosed requires a Boolean."
	if name == "text.transform" and (not values.function is String or values.function.is_empty()):
		return "Use a text conversion or the name of a registered Story Method query."
	if values.get("allow") != null and values.get("deny") != null: return "Text-tag filtering accepts either allow or deny."
	for key in ["allow", "deny"]:
		var allowed = values.get(key)
		if allowed != null and not (allowed is Array or allowed is Dictionary or allowed is String): return key + " requires tag names."
	return ""

static func apply(name: String, args: Array, kwargs: Dictionary, callback := Callable()) -> Variant:
	var values := options(name, args, kwargs)
	var source := preload("res://addons/rendot/language/value_operations.gd").py_string(values.s)
	if name == "text.transform": return transform(source, values.function, callback)
	var checking := name == "text.check_tags"
	var stack: Array[String] = []
	var result := ""
	var start := 0
	while start < source.length():
		var pos := source.find("{", start)
		if pos < 0: break
		if pos + 1 < source.length() and source[pos + 1] == "{":
			if not checking: result += source.substr(start, pos + 2 - start)
			start = pos + 2
			continue
		var end := source.find("}", pos + 1)
		if end < 0:
			if checking: return "Unclosed text tag at character %d." % pos
			break
		var tag := source.substr(pos + 1, end - pos - 1).get_slice("=", 0).get_slice(":", 0)
		var key := tag.trim_prefix("/")
		if checking:
			if tag.begins_with("/"):
				if stack.is_empty() or stack.back() != key: return "Mismatched closing text tag {" + tag + "}."
				stack.pop_back()
			elif tag in PAIRED: stack.append(tag)
			elif tag not in SINGLE and not tag.begins_with("#"): return "Unknown text tag {" + tag + "}."
		else:
			result += source.substr(start, pos - start)
			if values.get("allow") != null and key in values.allow or values.get("deny") != null and key not in values.deny:
				result += source.substr(pos, end + 1 - pos)
		start = end + 1
	if not checking: return result + source.substr(start)
	if values.get("check_unclosed", false) and not stack.is_empty(): return "Unclosed text tags: " + ", ".join(stack)
	return null

static func transform(source: String, method: String, callback: Callable) -> String:
	var output := ""
	var start := 0
	var cursor := 0
	while cursor < source.length():
		var opener := source[cursor]
		if opener not in ["[", "{"]:
			cursor += 1
			continue
		output += convert_run(source.substr(start, cursor - start), method, callback)
		var stop := cursor + 1
		if stop < source.length() and source[stop] == opener: stop += 1
		elif opener == "[":
			var field := preload("res://addons/rendot/language/text_substitution.gd").field_bounds(source, stop)
			stop = mini(source.length(), field.y + 1)
		else:
			var closer := "}"
			var depth := 1
			while stop < source.length() and depth > 0:
				if source[stop] == opener: depth += 1
				elif source[stop] == closer: depth -= 1
				stop += 1
		output += source.substr(cursor, stop - cursor)
		start = stop
		cursor = stop
	return output + convert_run(source.substr(start), method, callback)

static func convert_run(run: String, method: String, callback: Callable) -> String:
	if run.is_empty(): return ""
	match method:
		"upper": return run.to_upper()
		"lower": return run.to_lower()
		"capitalize": return run.left(1).to_upper() + run.substr(1).to_lower()
		"strip": return run.strip_edges()
	return callback.call(method, run) if callback.is_valid() else run
