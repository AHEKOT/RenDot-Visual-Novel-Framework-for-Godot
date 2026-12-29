@tool
extends RefCounted
## Joint quaternions from VNCCS Utils Pose Studio (see LICENSE.VNCCS_Utils.txt).
const DIGITS := ["thumb", "index", "middle", "ring", "pinky"]
const SHAPES := {
	"open_l": {
		"thumb_01": Quaternion(-0.13720545, 0.10832399, -0.17580928, 0.96877845),
		"thumb_02": Quaternion(-0.05073808, -0.01090424, -0.14398792, 0.98821770),
		"thumb_03": Quaternion(-0.06371840, 0.08495341, -0.07434587, 0.99156219),
		"index_01": Quaternion(-0.18234549, 0.07987601, 0.06454676, 0.97785667),
		"index_02": Quaternion(-0.05407697, 0.05773365, 0.04057683, 0.99604017),
		"index_03": Quaternion(-0.03489061, 0.03675637, 0.02603937, 0.99837546),
		"middle_01": Quaternion(-0.10180817, 0.05364755, 0.08713953, 0.98952703),
		"middle_02": Quaternion(-0.04778772, 0.05070542, 0.06608072, 0.99537864),
		"middle_03": Quaternion(-0.02147954, 0.01287091, 0.03274114, 0.99915013),
		"ring_01": Quaternion(-0.02497238, 0.04547249, 0.07280411, 0.99599608),
		"ring_02": Quaternion(-0.02409483, 0.01597408, 0.04781196, 0.99843792),
		"ring_03": Quaternion(-0.01637596, 0.01353907, 0.02954506, 0.99933759),
		"pinky_01": Quaternion(-0.01774751, 0.10553741, 0.11822537, 0.98720294),
		"pinky_02": Quaternion(-0.00848871, 0.02600225, 0.05697758, 0.99800069),
		"pinky_03": Quaternion(-0.00776962, 0.02050446, 0.05258939, 0.99837546),
	},
	"open_r": {
		"thumb_01": Quaternion(0.13720545, 0.10832399, -0.17580928, -0.96877845),
		"thumb_02": Quaternion(0.05073808, -0.01090424, -0.14398792, -0.98821770),
		"thumb_03": Quaternion(0.06371840, 0.08495341, -0.07434587, -0.99156219),
		"index_01": Quaternion(0.18234549, 0.07987601, 0.06454676, -0.97785667),
		"index_02": Quaternion(0.05407697, 0.05773365, 0.04057683, -0.99604017),
		"index_03": Quaternion(0.03489061, 0.03675637, 0.02603937, -0.99837546),
		"middle_01": Quaternion(0.10180817, 0.05364755, 0.08713953, -0.98952703),
		"middle_02": Quaternion(0.04778772, 0.05070542, 0.06608072, -0.99537864),
		"middle_03": Quaternion(0.02147954, 0.01287091, 0.03274114, -0.99915013),
		"ring_01": Quaternion(0.02497238, 0.04547249, 0.07280411, -0.99599608),
		"ring_02": Quaternion(0.02409483, 0.01597408, 0.04781196, -0.99843792),
		"ring_03": Quaternion(0.01637596, 0.01353907, 0.02954506, -0.99933759),
		"pinky_01": Quaternion(0.01774751, 0.10553741, 0.11822537, -0.98720294),
		"pinky_02": Quaternion(0.00848871, 0.02600225, 0.05697758, -0.99800069),
		"pinky_03": Quaternion(0.00776962, 0.02050446, 0.05258939, -0.99837546),
	},
	"chop_l": {
		"thumb_01": Quaternion(-0.11218644, 0.26479669, -0.08909711, 0.95360297),
		"thumb_02": Quaternion(0.05734454, 0.07153417, 0.16354501, 0.98226651),
		"thumb_03": Quaternion(0.01222400, 0.02912359, 0.03243518, 0.99897465),
		"index_01": Quaternion(0.05466868, 0.08260589, 0.19136776, 0.97650703),
		"index_02": Quaternion(-0.03055067, 0.02753454, 0.00244362, 0.99915091),
		"index_03": Quaternion(0.00000000, 0.00000000, 0.00000000, 1.00000000),
		"middle_01": Quaternion(-0.04932889, -0.02042916, 0.10591666, 0.99294057),
		"middle_02": Quaternion(-0.02009235, 0.04689745, 0.02297021, 0.99843342),
		"middle_03": Quaternion(-0.02147954, 0.01287091, 0.03274114, 0.99915013),
		"ring_01": Quaternion(-0.08884337, -0.09753072, 0.06901383, 0.98885373),
		"ring_02": Quaternion(-0.02409483, 0.01597408, 0.04781196, 0.99843792),
		"ring_03": Quaternion(-0.01637596, 0.01353907, 0.02954506, 0.99933759),
		"pinky_01": Quaternion(-0.21856009, -0.10206694, 0.15415458, 0.95814936),
		"pinky_02": Quaternion(-0.00848871, 0.02600225, 0.05697758, 0.99800069),
		"pinky_03": Quaternion(-0.00776962, 0.02050446, 0.05258939, 0.99837546),
	},
	"chop_r": {
		"thumb_01": Quaternion(0.11218644, 0.26479669, -0.08909711, -0.95360297),
		"thumb_02": Quaternion(-0.05734454, 0.07153417, 0.16354501, -0.98226651),
		"thumb_03": Quaternion(-0.01222400, 0.02912359, 0.03243518, -0.99897465),
		"index_01": Quaternion(-0.05466868, 0.08260589, 0.19136776, -0.97650703),
		"index_02": Quaternion(0.03055067, 0.02753454, 0.00244362, -0.99915091),
		"index_03": Quaternion(0.00000000, 0.00000000, 0.00000000, -1.00000000),
		"middle_01": Quaternion(0.04932889, -0.02042916, 0.10591666, -0.99294057),
		"middle_02": Quaternion(0.02009235, 0.04689745, 0.02297021, -0.99843342),
		"middle_03": Quaternion(0.02147954, 0.01287091, 0.03274114, -0.99915013),
		"ring_01": Quaternion(0.08884337, -0.09753072, 0.06901383, -0.98885373),
		"ring_02": Quaternion(0.02409483, 0.01597408, 0.04781196, -0.99843792),
		"ring_03": Quaternion(0.01637596, 0.01353907, 0.02954506, -0.99933759),
		"pinky_01": Quaternion(0.21856009, -0.10206694, 0.15415458, -0.95814936),
		"pinky_02": Quaternion(0.00848871, 0.02600225, 0.05697758, -0.99800069),
		"pinky_03": Quaternion(0.00776962, 0.02050446, 0.05258939, -0.99837546),
	},
	"fist_l": {
		"thumb_01": Quaternion(0.00000000, 0.00000000, 0.00000000, 1.00000000),
		"thumb_02": Quaternion(0.13240532, 0.18585495, 0.03511152, 0.97298199),
		"thumb_03": Quaternion(0.31377198, 0.03568241, 0.16222441, 0.93485675),
		"index_01": Quaternion(0.31172007, -0.33782550, -0.23015993, 0.85774760),
		"index_02": Quaternion(0.20284497, -0.21374311, -0.21912752, 0.93013490),
		"index_03": Quaternion(0.17198799, -0.30898586, -0.43370142, 0.82876471),
		"middle_01": Quaternion(0.14893447, -0.36184653, -0.34346409, 0.85376696),
		"middle_02": Quaternion(0.24238182, -0.14325827, -0.52974790, 0.80005955),
		"middle_03": Quaternion(0.14158699, -0.10226733, -0.26178854, 0.94918980),
		"ring_01": Quaternion(0.15112868, -0.27503519, -0.54035998, 0.78072201),
		"ring_02": Quaternion(0.30425554, 0.07194596, -0.34567127, 0.88473935),
		"ring_03": Quaternion(0.27012157, -0.14671027, -0.36337515, 0.87947083),
		"pinky_01": Quaternion(0.02843034, -0.13765410, -0.44215976, 0.88585428),
		"pinky_02": Quaternion(0.18528716, -0.10423429, -0.27993271, 0.93618458),
		"pinky_03": Quaternion(0.20503355, -0.06599099, -0.34942262, 0.91187185),
	},
	"fist_r": {
		"thumb_01": Quaternion(0.00000000, 0.00000000, 0.00000000, -1.00000000),
		"thumb_02": Quaternion(-0.13240532, 0.18585495, 0.03511152, -0.97298199),
		"thumb_03": Quaternion(-0.31377198, 0.03568241, 0.16222441, -0.93485675),
		"index_01": Quaternion(-0.31172007, -0.33782550, -0.23015993, -0.85774760),
		"index_02": Quaternion(-0.20284497, -0.21374311, -0.21912752, -0.93013490),
		"index_03": Quaternion(-0.17198799, -0.30898586, -0.43370142, -0.82876471),
		"middle_01": Quaternion(-0.14893447, -0.36184653, -0.34346409, -0.85376696),
		"middle_02": Quaternion(-0.24238182, -0.14325827, -0.52974790, -0.80005955),
		"middle_03": Quaternion(-0.14158699, -0.10226733, -0.26178854, -0.94918980),
		"ring_01": Quaternion(-0.15112868, -0.27503519, -0.54035998, -0.78072201),
		"ring_02": Quaternion(-0.30425554, 0.07194596, -0.34567127, -0.88473935),
		"ring_03": Quaternion(-0.27012157, -0.14671027, -0.36337515, -0.87947083),
		"pinky_01": Quaternion(-0.02843034, -0.13765410, -0.44215976, -0.88585428),
		"pinky_02": Quaternion(-0.18528716, -0.10423429, -0.27993271, -0.93618458),
		"pinky_03": Quaternion(-0.20503355, -0.06599099, -0.34942262, -0.91187185),
	},
}

static func blend(a: Quaternion, b: Quaternion, t: float) -> Quaternion:
	return (a * (1 - t) + (b if a.dot(b) >= 0 else -b) * t).normalized()

static func estimate(current: Dictionary, start: Dictionary, end: Dictionary) -> float:
	var best := INF
	var result := 0
	for i in 101:
		var score := 0.0
		for key in current:
			var q := blend(start[key], end[key], i * 0.01)
			score += acos(minf(1, absf(q.dot(current[key]))))
		if score < best:
			best = score
			result = i
	return result * 0.01

static func sample(rig: Skeleton3D, side: String) -> Dictionary:
	var current := {}
	var start := {}
	var chop: Dictionary = SHAPES["chop_" + side]
	var opened: Dictionary = SHAPES["open_" + side]
	for key in chop: current[key] = rig.get_bone_pose_rotation(rig.find_bone(key + "_" + side))
	var spread := estimate(current, chop, opened)
	for key in chop: start[key] = blend(chop[key], opened[key], spread)
	var values := {"spread": spread, "grasp": 0.0}
	for digit in DIGITS:
		var finger := {}
		for key: String in current:
			if key.begins_with(digit): finger[key] = current[key]
		values[digit] = estimate(finger, start, SHAPES["fist_" + side])
		values.grasp += values[digit] / 5.0
	return values

static func apply(rig: Skeleton3D, side: String, values: Dictionary, key: String, value: float) -> void:
	if key == "grasp":
		var old: float = values.grasp
		for digit in DIGITS:
			var v: float = values[digit]
			values[digit] = lerpf(v, 1, (value - old) / (1 - old)) if value > old else v * value / maxf(old, 0.00001)
	values[key] = value
	for part: String in SHAPES["chop_" + side]:
		var start := blend(SHAPES["chop_" + side][part], SHAPES["open_" + side][part], values.spread)
		var q := start.slerp(SHAPES["fist_" + side][part], values[part.get_slice("_", 0)])
		rig.set_bone_pose_rotation(rig.find_bone(part + "_" + side), q.normalized())
