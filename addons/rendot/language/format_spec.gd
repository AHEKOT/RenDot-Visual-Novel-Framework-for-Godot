@tool
extends RefCounted
## Bounded native field formatting. Other Python mini-language features are explicit gaps.
var error := ""

func parse(spec: String) -> Dictionary:
	error = ""
	if spec.is_empty(): return {}
	var pattern := RegEx.create_from_string("^(?:(.)([<^>])|([<^>]))?([+ -])?(0)?([0-9]+)?(?:\\.([0-9]+))?([dfs%]?)$")
	var found := pattern.search(spec)
	if found == null:
		error = "Unsupported text format specification: " + spec
		return {}
	var width := int(found.get_string(6))
	var precision := int(found.get_string(7)) if not found.get_string(7).is_empty() else -1
	if width > 1024 or precision > 12:
		error = "Text format width is limited to 1024 and precision to 12."
		return {}
	return {"fill": found.get_string(1), "align": found.get_string(2) + found.get_string(3), "sign": found.get_string(4), "zero": not found.get_string(5).is_empty(), "width": width, "precision": precision, "type": found.get_string(8)}

func render(value, spec: String) -> String:
	var options := parse(spec)
	if not error.is_empty(): return ""
	if spec.is_empty(): return plain(value)
	var numeric := value is int or value is float
	var kind: String = options.type
	if numeric and not is_finite(float(value)):
		error = "Text formatting requires a finite number."; return ""
	if kind in ["d", "f", "%"] and not numeric:
		error = "Numeric text formatting requires a number."; return ""
	if kind == "d" and not value is int:
		error = "Decimal integer formatting requires an integer."; return ""
	if kind == "s" and not (value is String or value is StringName):
		error = "String text formatting requires text."; return ""
	if not numeric and (not options.sign.is_empty() or options.zero):
		error = "Numeric sign and zero padding require a number."; return ""
	var result := plain(value)
	if kind in ["f", "%"]:
		var number: float = float(value) * (100.0 if kind == "%" else 1.0)
		if not is_finite(number): error = "Text format value exceeds the numeric range."; return ""
		result = ("%." + str(6 if options.precision < 0 else options.precision) + "f") % number
		if kind == "%": result += "%"
	elif options.precision >= 0:
		if not numeric and (kind == "s" or kind.is_empty()): result = result.left(options.precision)
		else: error = "Precision requires f, %, or string formatting."; return ""
	if numeric and not result.begins_with("-") and options.sign in ["+", " "]: result = options.sign + result
	var amount := maxi(0, options.width - result.length())
	var fill: String = options.fill if not options.fill.is_empty() else " "
	var align: String = options.align if not options.align.is_empty() else ">" if numeric else "<"
	if options.zero and options.align.is_empty():
		if result.left(1) in ["+", "-", " "]: return result.left(1) + "0".repeat(amount) + result.substr(1)
		return "0".repeat(amount) + result
	if align == "<": return result + fill.repeat(amount)
	if align == "^": return fill.repeat(amount / 2) + result + fill.repeat(amount - amount / 2)
	return fill.repeat(amount) + result

func plain(value) -> String:
	return "None" if value == null else ("True" if value else "False") if value is bool else str(value)
