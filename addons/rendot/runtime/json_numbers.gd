@tool
extends RefCounted
## Preserve integer types, signed 64-bit values and doubles changed by native JSON parsing.
const MAX_EXACT_FLOAT_INTEGER := 9007199254740991

static func integer_text_valid(value) -> bool:
	return value is String and value.is_valid_int() and str(value.to_int()) == value

static func float_bits(value: float) -> String:
	return PackedFloat64Array([value]).to_byte_array().hex_encode()

static func float_bits_valid(value) -> bool:
	if not value is String or value.length() != 16: return false
	for digit in value:
		if digit not in "0123456789abcdef": return false
	return is_finite(value.hex_decode().decode_double(0))

static func rounded_float(value: float) -> float:
	return JSON.parse_string(JSON.stringify(value, "", true, true))

static func collect(value, path: Array, result: Array) -> void:
	if value is int:
		result.append({"path": path.duplicate(), "value": str(value)} if value > MAX_EXACT_FLOAT_INTEGER or value < -MAX_EXACT_FLOAT_INTEGER else path.duplicate())
	elif value is float and is_finite(value) and float_bits(rounded_float(value)) != float_bits(value):
		result.append({"path": path.duplicate(), "float_bits": float_bits(value)})
	elif value is Dictionary:
		for key in value: collect(value[key], path + [str(key) if key is StringName else key], result)
	elif value is Array:
		for i in value.size(): collect(value[i], path + [i], result)

static func restore(data: Dictionary, paths) -> bool:
	if not paths is Array: return false
	var changes := []
	var visited := {}
	for entry in paths:
		var path = entry
		var exact = null
		if entry is Dictionary:
			if entry.size() != 2 or not entry.has("path"): return false
			path = entry.path
			if entry.has("float_bits"):
				if not float_bits_valid(entry.float_bits): return false
				exact = entry.float_bits.hex_decode().decode_double(0)
			else:
				if not integer_text_valid(entry.get("value")): return false
				exact = entry.value.to_int()
		if not path is Array or path.is_empty(): return false
		var resolved_path := []
		var parent = data
		for i in path.size():
			var key = path[i]
			if parent is Array:
				if not (key is int or key is float) or not is_finite(float(key)) or key < 0 or key >= parent.size() or key != int(key): return false
				key = int(key)
			elif parent is Dictionary:
				if not key is String or not parent.has(key): return false
			else: return false
			resolved_path.append(key)
			if i == path.size() - 1:
				var identity := JSON.stringify(resolved_path)
				if visited.has(identity): return false
				visited[identity] = true
				var number = parent[key]
				if not (number is int or number is float) or not is_finite(float(number)): return false
				if exact != null:
					if exact is float:
						if not number is float or number != exact and number != rounded_float(exact): return false
					elif number is int and number != exact or float(number) != float(exact): return false
				elif number is float and (absf(number) > MAX_EXACT_FLOAT_INTEGER or number != int(number)): return false
				changes.append([parent, key, int(number) if exact == null else exact])
			else: parent = parent[key]
	for change in changes: change[0][change[1]] = change[2]
	return true

# Debug and RPC clients send plain JSON without our save metadata. Keep the
# original number tokens, including the distinction between 3 and 3.0.
static var number_tokens := RegEx.create_from_string(r'"(?:[^"\\]++|\\.)*"|-?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?')

static func parse_request(text: String) -> Variant:
	var data = JSON.parse_string(text)
	if not data is Dictionary: return null
	var numbers := []
	for token in number_tokens.search_all(text):
		var literal: String = token.get_string()
		if literal.begins_with('"'): continue
		numbers.append(literal)
	numbers.reverse()
	if not restore_tokens(data, numbers) or not numbers.is_empty(): return null
	return data

static func restore_tokens(container, numbers: Array) -> bool:
	for key in range(container.size()) if container is Array else container.keys():
		var value = container[key]
		if value is Dictionary or value is Array:
			if not restore_tokens(value, numbers): return false
		elif value is float or value is int:
			if numbers.is_empty(): return false
			var literal: String = numbers.pop_back()
			if literal.is_valid_int():
				if literal != "-0" and not integer_text_valid(literal): return false
				container[key] = literal.to_int()
	return true
