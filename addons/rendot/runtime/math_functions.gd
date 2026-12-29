@tool
extends "res://addons/rendot/runtime/native_extension.gd"
## Only explicitly imported names are registered. No module or callable is loaded from the source.
const Operations = preload("res://addons/rendot/language/value_operations.gd")
const CONSTANTS := {"pi": PI, "tau": TAU, "e": 2.718281828459045}
const ARITY := {
	"sqrt": 1, "pow": 2, "fabs": 1, "ceil": 1, "floor": 1, "trunc": 1, "fmod": 2,
	"sin": 1, "cos": 1, "tan": 1, "asin": 1, "acos": 1, "atan": 1, "atan2": 2,
	"sinh": 1, "cosh": 1, "tanh": 1, "asinh": 1, "acosh": 1, "atanh": 1,
	"degrees": 1, "radians": 1, "exp": 1, "log": 1, "log2": 1, "log10": 1,
	"isclose": 2, "isfinite": 1, "isnan": 1, "isinf": 1, "hypot": 0,
}

func bindings() -> Dictionary:
	return {}

static func argument_error(op: String, count: int, keywords: Array) -> String:
	if op in ARITY and (count == ARITY[op] or op == "log" and count == 2 or op == "hypot"):
		if keywords.is_empty() or op == "isclose" and keywords.all(func(key): return key in ["rel_tol", "abs_tol"]): return ""
	return "Invalid arguments for math." + op + "."

static func evaluate(op: String, args: Array, kwargs: Dictionary) -> Dictionary:
	var problem := argument_error(op, args.size(), kwargs.keys())
	if not problem.is_empty(): return {"error": problem}
	for number in args + kwargs.values():
		if not Operations.numeric(number) and not number is bool:
			return {"error": "math." + op + " requires finite numbers."}
	if op == "hypot":
		var scale := 0.0
		for number in args: scale = maxf(scale, absf(float(number)))
		if scale == 0.0: return {"value": 0.0}
		var squares := 0.0
		for number in args: squares += (float(number) / scale) ** 2
		return finite_result(op, scale * sqrt(squares))
	var x := float(args[0])
	var y := float(args[1]) if args.size() > 1 else 0.0
	# Godot clamps asin/acos outside [-1, 1]. Source expressions signal a domain error.
	if op in ["asin", "acos"] and absf(x) > 1.0: return {"error": "math." + op + " requires a number in [-1, 1]."}
	var result: float
	match op:
		"sqrt": result = sqrt(x)
		"pow": result = pow(x, y)
		"fabs": result = absf(x)
		"ceil", "floor", "trunc":
			if not args[0] is float: return {"value": int(args[0])}
			if x < float(Operations.MINIMUM) or x >= float(Operations.MAXIMUM): return {"error": Operations.INTEGER_OVERFLOW}
			return {"value": ceili(x) if op == "ceil" else floori(x) if op == "floor" else int(x)}
		"fmod":
			if y == 0.0: return {"error": "math.fmod requires a nonzero divisor."}
			result = fmod(x, y)
		"sin": result = sin(x)
		"cos": result = cos(x)
		"tan": result = tan(x)
		"asin": result = asin(x)
		"acos": result = acos(x)
		"atan": result = atan(x)
		"atan2": result = atan2(x, y)
		"sinh": result = sinh(x)
		"cosh": result = cosh(x)
		"tanh": result = tanh(x)
		"asinh": result = asinh(x)
		"acosh": result = acosh(x)
		"atanh": result = atanh(x)
		"degrees": result = rad_to_deg(x)
		"radians": result = deg_to_rad(x)
		"exp": result = exp(x)
		"log", "log2", "log10":
			if op == "log2": y = 2.0
			elif op == "log10": y = 10.0
			elif args.size() == 1: return finite_result(op, log(x))
			if y <= 0.0 or y == 1.0: return {"error": "Invalid logarithm base."}
			result = log(x) / log(y)
		"isclose":
			var relative := float(kwargs.get("rel_tol", 1e-9))
			var absolute := float(kwargs.get("abs_tol", 0.0))
			if relative < 0.0 or absolute < 0.0: return {"error": "math.isclose requires non-negative tolerances."}
			return {"value": absf(x - y) <= maxf(absolute, relative * maxf(absf(x), absf(y)))}
		"isfinite": return {"value": is_finite(x)}
		"isnan": return {"value": is_nan(x)}
		"isinf": return {"value": is_inf(x)}
	return finite_result(op, result)

static func finite_result(op: String, result: float) -> Dictionary:
	if not is_finite(result): return {"error": "math." + op + " result is outside the finite numeric domain."}
	return {"value": result}

func invoke(name: String, args: Array, kwargs: Dictionary, runner) -> Dictionary:
	var calls := bindings()
	if not calls.has(name): return {"handled": false}
	var result := evaluate(calls[name], args, kwargs)
	if result.has("error"): runner.expressions.fail(result.error)
	return {"handled": true, "value": result.get("value")}
