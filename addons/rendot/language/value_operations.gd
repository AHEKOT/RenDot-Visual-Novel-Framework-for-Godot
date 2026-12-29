@tool
extends RefCounted
## Shared native value semantics for story expressions and generated GUI bindings.
const MINIMUM := -9223372036854775808
const MAXIMUM := 9223372036854775807
const MAX_ITEMS := 1000000
const INTEGER_OVERFLOW := "Integer result exceeds the native signed 64-bit range."
const BUILTIN_ARITIES := {"str": [0, 1], "int": [0, 1], "float": [0, 1], "bool": [0, 1], "len": [1, 1], "max": [1, MAX_ITEMS], "min": [1, MAX_ITEMS], "abs": [1, 1], "absolute": [1, 1], "range": [1, 3], "enumerate": [1, 2], "hasattr": [2, 2],
	"sum": [1, 2], "all": [1, 1], "any": [1, 1], "list": [0, 1], "tuple": [0, 1], "dict": [0, 1], "sorted": [1, 1]}
const VALUE_METHODS := ["join", "strip", "lower", "upper", "capitalize", "replace", "format", "get", "items", "keys", "values"]

static func builtin_shape(name: String, count: int, keywords: Array) -> String:
	var arity: Array = BUILTIN_ARITIES[name]
	if count >= arity[0] and count <= arity[1]:
		if keywords.is_empty() or name == "dict": return ""
		if count == 1 and (name == "sum" and keywords == ["start"] or name in ["min", "max"] and keywords == ["default"] or name == "sorted" and keywords == ["reverse"]): return ""
	return "Invalid arguments for " + name + "."

static func add_total(total, item) -> Dictionary:
	if not numeric(item) and not item is bool: return {"error": "sum requires finite numbers."}
	return binary("Add", int(total) if total is bool else total, int(item) if item is bool else item)

static func builtin(name: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var problem := builtin_shape(name, args.size(), kwargs.keys())
	if not problem.is_empty(): return {"error": problem}
	if name == "dict":
		var result := {}
		if not args.is_empty():
			if args[0] is Dictionary: result = args[0].duplicate()
			elif args[0] is Array:
				for pair in args[0]:
					if not pair is Array or pair.size() != 2 or not pair[0] is String: return {"error": "dict requires pairs with string keys."}
					result[pair[0]] = pair[1]
			else: return {"error": "dict requires a dictionary or a list of pairs."}
		result.merge(kwargs, true)
		return {"value": result}
	if args.is_empty():
		return {"value": {"str": "", "bool": false, "float": 0.0, "int": 0, "list": [], "tuple": []}[name]}
	var value = args[0]
	match name:
		"str":
			return {"value": py_string(value)}
		"float":
			if not (numeric(value) or value is bool or value is String and value.is_valid_float()):
				return {"error": "float requires a finite number or numeric string."}
			var number := float(value)
			return {"value": number} if is_finite(number) else {"error": "float result must be finite."}
		"bool":
			return {"value": truth(value)}
		"len":
			if value is String: return {"value": value.length()}
			if value is Array or value is Dictionary: return {"value": value.size()}
			return {"error": "len requires a string or collection."}
		"hasattr":
			return {"value": value is Dictionary and value.has(str(args[1]))}
		"list", "tuple", "sorted", "any", "all", "sum", "min", "max":
			var items: Array = args
			if name not in ["min", "max"] or args.size() == 1:
				if value is Array: items = value
				elif value is Dictionary: items = value.keys()
				elif value is String: items = Array(value.split("")) if not value.is_empty() else []
				else: return {"error": name + " requires a collection or string."}
			if items.size() > MAX_ITEMS: return {"error": name + " exceeds the native size limit."}
			if name in ["list", "tuple"]: return {"value": items.duplicate()}
			if name == "any": return {"value": items.any(truth)}
			if name == "all": return {"value": items.all(truth)}
			if name == "sum":
				var total = args[1] if args.size() == 2 else kwargs.get("start", 0)
				if not numeric(total) and not total is bool: return {"error": "sum requires a numeric start."}
				for item in items:
					var added := add_total(total, item)
					if added.has("error"): return added
					total = added.value
				return {"value": total}
			if name == "sorted":
				if not items.all(numeric) and not items.all(func(item): return item is String):
					return {"error": "sorted requires finite numbers or strings."}
				var order := range(items.size())
				var direction := "Gt" if truth(kwargs.get("reverse")) else "Lt"
				# Godot's sort is unstable. Equal numeric values can still have distinct types.
				order.sort_custom(func(a, b): return a < b if equal(items[a], items[b]) else comparison(direction, items[a], items[b]).value)
				return {"value": order.map(func(index): return items[index])}
			if items.is_empty() and kwargs.has("default"): return {"value": kwargs.default}
			if items.is_empty() or not (items.all(numeric) or items.all(func(item): return item is String)):
				return {"error": "min/max require a nonempty collection of finite numbers or strings."}
			var extreme = items[0]
			var operator := "Gt" if name == "max" else "Lt"
			for index in range(1, items.size()):
				var item = items[index]
				if comparison(operator, item, extreme).value: extreme = item
			return {"value": extreme}
		"range":
			if not args.all(func(item): return item is int): return {"error": "range requires integer arguments."}
			var first: int = 0 if args.size() == 1 else value
			var end: int = value if args.size() == 1 else args[1]
			var step: int = args[2] if args.size() == 3 else 1
			return integer_range(first, end, step)
		"int":
			if value is String and value.is_valid_int():
				var negative: bool = value.begins_with("-")
				var digits: String = value.trim_prefix("-").trim_prefix("+").lstrip("0")
				var limit := "9223372036854775808" if negative else "9223372036854775807"
				if digits.length() > limit.length() or digits.length() == limit.length() and digits > limit:
					return {"error": INTEGER_OVERFLOW}
			elif value is float and is_finite(value):
				# The first double at or above INT64_MAX is already outside the integer range.
				if value < float(MINIMUM) or value >= float(MAXIMUM): return {"error": INTEGER_OVERFLOW}
			elif not (value is int or value is bool):
				return {"error": "int requires a finite number or integer string."}
			return {"value": int(value)}
		"absolute":
			if not numeric(value): return {"error": "absolute requires a finite coordinate."}
			return {"value": {"absolute": float(value), "relative": 0.0}}
		"abs":
			if not numeric(value): return {"error": "abs requires a finite number."}
			if value is int and value == MINIMUM: return {"error": INTEGER_OVERFLOW}
			return {"value": abs(value)}
		"enumerate":
			if not value is Array or args.size() == 2 and not args[1] is int:
				return {"error": "enumerate requires an array and optional integer start."}
			var offset: int = args[1] if args.size() == 2 else 0
			if not value.is_empty() and offset > MAXIMUM - (value.size() - 1): return {"error": INTEGER_OVERFLOW}
			var result := []
			for index in value.size(): result.append([offset + index, value[index]])
			return {"value": result}
	return {"error": "Unsupported built-in function."}

static func integer_range(first: int, end: int, step: int) -> Dictionary:
	if step == 0: return {"error": "range step cannot be zero."}
	var values := []
	var index := first
	while index < end if step > 0 else index > end:
		if values.size() == MAX_ITEMS: return {"error": "range exceeds the native size limit."}
		values.append(index)
		if step > 0 and index > MAXIMUM - step or step < 0 and index < MINIMUM - step: break
		index += step
	return {"value": values}

static func py_string(value) -> String:
	if value == null: return "None"
	if value is bool: return "True" if value else "False"
	return str(value)

static func unique_shape(count: int, keywords: Array) -> String:
	return "collections.unique accepts zero or one positional collection and no keywords." if count > 1 or not keywords.is_empty() else ""

static func unique_error(args: Array, kwargs: Dictionary) -> String:
	var shape := unique_shape(args.size(), kwargs.keys())
	if not shape.is_empty(): return shape
	if not args.is_empty():
		if not (args[0] is Array or args[0] is Dictionary or args[0] is String): return "collections.unique requires a collection or string."
		var size: int = args[0].length() if args[0] is String else args[0].size()
		if size > 10000: return "collections.unique accepts at most 10000 entries."
	if not preload("res://addons/rendot/language/native_api.gd").state_value_valid(args): return "collections.unique requires finite serializable data."
	return ""

static func unique(args: Array, kwargs: Dictionary = {}) -> Dictionary:
	var error: String = unique_error(args, kwargs)
	if not error.is_empty(): return {"error": error}
	var result := []
	# ponytail: bounded linear deduplication; hash scalar keys if large collections become an authoring need.
	for item in args[0] if not args.is_empty() else []:
		if not contains(result, item): result.append(item)
	return {"value": result.duplicate(true)}

static func numeric(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func truth(value) -> bool:
	if value == null: return false
	if value is Array or value is Dictionary or value is String: return not value.is_empty()
	return bool(value)

static func subscript(value, key) -> Dictionary:
	if value is Dictionary and value.has(key): return {"value": value[key]}
	if (value is Array or value is String) and key is int:
		var count: int = value.size() if value is Array else value.length()
		if key >= -count and key < count: return {"value": value[key]}
	return {"error": "Invalid subscript."}

static func value_method(receiver, method: String, args: Array, kwargs: Dictionary) -> Dictionary:
	if method in ["get", "items", "keys", "values"]:
		if not receiver is Dictionary: return {"error": method + " requires a dictionary."}
		if method == "get":
			if args.size() not in [1, 2] or not kwargs.is_empty(): return {"error": "get requires a key and optional default."}
			return {"value": receiver.get(args[0], args[1] if args.size() == 2 else null)}
		if not args.is_empty() or not kwargs.is_empty(): return {"error": method + " takes no arguments."}
		if method == "keys": return {"value": receiver.keys()}
		if method == "values": return {"value": receiver.values()}
		return {"value": receiver.keys().map(func(key): return [key, receiver[key]])}
	if not receiver is String: return {"error": method + " requires a string."}
	if method == "join":
		if args.size() != 1 or not kwargs.is_empty(): return {"error": "join requires one iterable of strings."}
		var parts := builtin("list", args, {})
		if parts.has("error"): return parts
		var size: int = maxi(0, parts.value.size() - 1) * receiver.length()
		for part in parts.value:
			if not part is String: return {"error": "join requires strings."}
			size += part.length()
			if size > MAX_ITEMS: return {"error": "Joined text exceeds the native size limit."}
		return {"value": receiver.join(parts.value)}
	if method == "format":
		var formatter := preload("res://addons/rendot/language/string_format.gd").new()
		var formatted := formatter.format(receiver, args, kwargs, MAX_ITEMS)
		return {"value": formatted} if formatter.error.is_empty() else {"error": formatter.error}
	if method == "replace":
		if args.size() != 2 or not args.all(func(arg): return arg is String) or not kwargs.is_empty(): return {"error": "replace requires two strings."}
		var source: String = receiver
		var needle: String = args[0]
		var replacement: String = args[1]
		var length := source.length()
		if not needle.is_empty(): length += source.count(needle) * (replacement.length() - needle.length())
		if length > MAX_ITEMS: return {"error": "Replacement exceeds the native size limit."}
		return {"value": source.replace(needle, replacement)}
	if not args.is_empty() or not kwargs.is_empty(): return {"error": method + " takes no arguments."}
	match method:
		"strip": return {"value": receiver.strip_edges()}
		"lower": return {"value": receiver.to_lower()}
		"upper": return {"value": receiver.to_upper()}
		"capitalize": return {"value": receiver.left(1).to_upper() + receiver.substr(1).to_lower()}
	return {"error": "Unknown value method: " + method}

static func comparison(operator: String, left, right) -> Dictionary:
	if operator in ["Lt", "LtE", "Gt", "GtE"] and not (numeric(left) and numeric(right) or left is String and right is String): return {"error": "Ordered comparison requires two numbers or two strings."}
	if operator in ["In", "NotIn"] and not (right is Array or right is Dictionary or right is String and left is String): return {"error": "Membership requires a collection or two strings."}
	if operator in ["In", "NotIn"] and right is Array:
		var found := contains(right, left)
		return {"value": found if operator == "In" else not found}
	if operator in ["Eq", "NotEq"]:
		var matches := equal(left, right)
		return {"value": matches if operator == "Eq" else not matches}
	if operator in ["Lt", "LtE", "Gt", "GtE"]:
		if left is int and right is float and is_finite(right):
			left = compare_integer_to_float(left, right)
			right = 0
		elif left is float and right is int and is_finite(left):
			left = -compare_integer_to_float(right, left)
			right = 0
	match operator:
		"Is": return {"value": is_same(left, right)}
		"IsNot": return {"value": not is_same(left, right)}
		"Lt": return {"value": left < right}
		"LtE": return {"value": left <= right}
		"Gt": return {"value": left > right}
		"GtE": return {"value": left >= right}
		"In": return {"value": left in right}
		"NotIn": return {"value": left not in right}
	return {"error": "Unsupported comparison."}

static func contains(items: Array, value) -> bool:
	return items.any(func(item): return equal(value, item))

static func equal(left, right, depth := 0) -> bool:
	if left is bool and numeric(right): left = int(left)
	if right is bool and numeric(left): right = int(right)
	if left is int and right is float and is_finite(right): return compare_integer_to_float(left, right) == 0
	if left is float and right is int and is_finite(left): return compare_integer_to_float(right, left) == 0
	if typeof(left) != typeof(right):
		return (left is String or left is StringName) and (right is String or right is StringName) and str(left) == str(right)
	if left is Array or left is Dictionary:
		if is_same(left, right): return true
		if depth > 128 or left.size() != right.size(): return false
		for key in range(left.size()) if left is Array else left:
			if left is Dictionary and not right.has(key): return false
			if not equal(left[key], right[key], depth + 1): return false
		return true
	return left == right

static func compare_integer_to_float(integer: int, decimal: float) -> int:
	if decimal >= -float(MINIMUM): return -1
	if decimal < float(MINIMUM): return 1
	var whole := int(decimal)
	if integer < whole: return -1
	if integer > whole: return 1
	if float(whole) < decimal: return -1
	if float(whole) > decimal: return 1
	return 0

static func unary(operator: String, value) -> Dictionary:
	match operator:
		"Not": return {"value": not truth(value)}
		"Invert": return {"value": ~value} if value is int else {"error": "Bitwise inversion requires an integer."}
		"UAdd", "USub":
			if not numeric(value): return {"error": "Unary arithmetic requires a finite number."}
			if operator == "USub" and value is int and value == MINIMUM: return {"error": "Integer result exceeds the native signed 64-bit range."}
			return {"value": -value if operator == "USub" else value}
	return {"error": "Unsupported unary operator."}

@warning_ignore("integer_division")
static func multiply(left: int, right: int) -> Dictionary:
	if left > 0 and (right > 0 and left > MAXIMUM / right or right < 0 and right < MINIMUM / left) or left < 0 and (right > 0 and left < MINIMUM / right or right < 0 and left < MAXIMUM / right):
		return {"error": "Integer result exceeds the native signed 64-bit range."}
	return {"value": left * right}

@warning_ignore("integer_division")
static func binary(operator: String, left, right) -> Dictionary:
	if operator == "BitOr":
		if left is int and right is int: return {"value": left | right}
		if left is Dictionary and right is Dictionary:
			var merged: Dictionary = left.merged(right, true)
			if merged.size() > MAX_ITEMS: return {"error": "Dictionary union exceeds the native size limit."}
			return {"value": merged}
		return {"error": "Union requires two integers or two dictionaries."}
	if operator == "Add" and typeof(left) == typeof(right) and (left is String or left is Array):
		if (left.length() if left is String else left.size()) + (right.length() if right is String else right.size()) > MAX_ITEMS: return {"error": "Concatenation exceeds the native size limit."}
		return {"value": left + right}
	if operator == "Mult" and (left is String or left is Array or right is String or right is Array):
		var items = left if left is String or left is Array else right
		var count = right if left is String or left is Array else left
		if not count is int: return {"error": "Sequence repetition requires an integer."}
		var size: int = items.length() if items is String else items.size()
		if size == 0 or count <= 0: return {"value": "" if items is String else []}
		if count > MAX_ITEMS / size: return {"error": "Repetition exceeds the native size limit."}
		if items is String: return {"value": items.repeat(count)}
		var repeated := []
		for _iteration in count: repeated.append_array(items)
		return {"value": repeated}
	if not numeric(left) or not numeric(right): return {"error": "Operator " + operator + " requires finite numeric operands."}
	var integers: bool = left is int and right is int
	var result
	match operator:
		"Add":
			if integers and (right > 0 and left > MAXIMUM - right or right < 0 and left < MINIMUM - right): return {"error": "Integer result exceeds the native signed 64-bit range."}
			result = left + right
		"Sub":
			if integers and (right > 0 and left < MINIMUM + right or right < 0 and left > MAXIMUM + right): return {"error": "Integer result exceeds the native signed 64-bit range."}
			result = left - right
		"Mult":
			if integers: return multiply(left, right)
			result = left * right
		"Div", "FloorDiv", "Mod":
			if right == 0: return {"error": "Division or modulo by zero."}
			if operator == "Div": result = float(left) / float(right)
			elif integers:
				if left == MINIMUM and right == -1: return {"value": 0} if operator == "Mod" else {"error": "Integer result exceeds the native signed 64-bit range."}
				var remainder: int = left % right
				var quotient: int = left / right
				if remainder != 0 and (remainder < 0) != (right < 0):
					remainder += right
					quotient -= 1
				result = remainder if operator == "Mod" else quotient
			else:
				var remainder := fmod(float(left), float(right))
				var quotient: float = (float(left) - remainder) / float(right)
				if remainder != 0 and (remainder < 0) != (right < 0):
					remainder += right
					quotient -= 1.0
				elif remainder == 0: remainder = -0.0 if right < 0 else 0.0
				if operator == "Mod": result = remainder
				elif quotient == 0:
					# Preserve the quotient's zero sign without multiplying it away.
					var sign_bit: int = (PackedFloat64Array([float(left)]).to_byte_array()[7] ^ PackedFloat64Array([float(right)]).to_byte_array()[7]) & 128
					result = -0.0 if sign_bit != 0 else 0.0
				else:
					result = floor(quotient)
					if quotient - result > 0.5: result += 1.0
		"Pow":
			if left == 0 and right < 0: return {"error": "Zero cannot be raised to a negative power."}
			if integers and right >= 0:
				var power: int = right
				var base: int = left
				var accumulated := 1
				while power > 0:
					if power % 2 != 0:
						var product := multiply(accumulated, base)
						if product.has("error"): return product
						accumulated = product.value
					power /= 2
					if power > 0:
						var squared := multiply(base, base)
						if squared.has("error"): return squared
						base = squared.value
				return {"value": accumulated}
			result = pow(float(left), float(right))
		_: return {"error": "Unsupported binary operator."}
	return {"value": result} if numeric(result) else {"error": "Arithmetic result is not finite."}
