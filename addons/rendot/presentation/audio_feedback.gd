extends RefCounted
## Stereo sections used when a channel needs a phase response, a parametric
## peak or a filter in a delay loop. State is private to one active route.
const CUSTOM := ["audio_filter.allpass", "audio_filter.peaking", "audio_filter.comb"]

class Biquad:
	var b0 := 1.0
	var b1 := 0.0
	var b2 := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var first := Vector2.ZERO
	var second := Vector2.ZERO

	func _init(item: Dictionary, rate: float) -> void:
		# Normalized second-order sections (Audio EQ Cookbook).
		var angle := TAU * minf(item.frequency / rate, 0.49999)
		var c := cos(angle)
		var alpha := sin(angle) / (2.0 * maxf(item.q, 0.00001))
		var a0 := 1.0 + alpha
		a1 = -2.0 * c
		a2 = 1.0 - alpha
		match item.effect:
			"audio_filter.allpass":
				b0 = a2
				b1 = a1
				b2 = a0
			"audio_filter.peaking":
				var amplitude := db_to_linear(float(item.gain) * 0.5)
				b0 = 1.0 + alpha * amplitude
				b1 = a1
				b2 = 1.0 - alpha * amplitude
				a0 = 1.0 + alpha / amplitude
				a2 = 1.0 - alpha / amplitude
			"audio_filter.lowpass":
				b1 = 1.0 - c
				b0 = b1 * 0.5
				b2 = b0
			"audio_filter.highpass":
				b0 = (1.0 + c) * 0.5
				b1 = -2.0 * b0
				b2 = b0
			"audio_filter.notch":
				b1 = a1
				b2 = 1.0
			"audio_filter.bandpass":
				b0 = alpha
				b2 = -alpha
		b0 /= a0
		b1 /= a0
		b2 /= a0
		a1 /= a0
		a2 /= a0

	func process(frames: PackedVector2Array) -> void:
		var z1 := first
		var z2 := second
		for i in frames.size():
			var x := frames[i]
			var y := x * b0 + z1
			z1 = x * b1 - y * a1 + z2
			z2 = x * b2 - y * a2
			frames[i] = y
		first = z1
		second = z2

class Comb:
	var ring := PackedVector2Array()
	var delay := Vector2i.ZERO
	var cursor := 0
	var feedback := []
	var gain := 1.0
	var dry := true

	func _init(item: Dictionary, rate: float) -> void:
		var times: Array = item.delay if item.delay is Array else [item.delay, item.delay]
		delay = Vector2i(maxi(1, roundi(times[0] * rate)), maxi(1, roundi(times[1] * rate)))
		ring.resize(maxi(delay.x, delay.y))
		gain = item.multiplier
		dry = item.wet
		for stage in item.filter:
			match stage.effect:
				"audio_filter.gain": gain *= db_to_linear(stage.db)
				"audio_filter.multiply": gain *= stage.multiplier
				"audio_filter.null_filter": pass
				_: feedback.append(Biquad.new(stage, rate))

	func process(frames: PackedVector2Array) -> void:
		var size := ring.size()
		var start := 0
		var delayed := PackedVector2Array()
		# Each block ends before its first write can feed back into a read.
		while start < frames.size():
			var count := mini(frames.size() - start, mini(delay.x, delay.y))
			delayed.resize(count)
			for i in count:
				var at := cursor + size + i
				delayed[i] = Vector2(ring[(at - delay.x) % size].x, ring[(at - delay.y) % size].y)
			for section in feedback: section.process(delayed)
			for i in count:
				var echo := delayed[i] * gain
				# A boost inside the loop can exceed unity even with low feedback.
				var combined := (frames[start + i] + echo).clampf(-8.0, 8.0)
				ring[(cursor + i) % size] = combined
				frames[start + i] = combined if dry else echo.clampf(-8.0, 8.0)
			cursor = (cursor + count) % size
			start += count

var stages := []

func _init(chain: Array, rate: float) -> void:
	for item in chain:
		if item.effect == "audio_filter.comb": stages.append(Comb.new(item, rate))
		else: stages.append(Biquad.new(item, rate))

func process(frames: PackedVector2Array) -> void:
	for stage in stages: stage.process(frames)
