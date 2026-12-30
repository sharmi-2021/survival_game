class_name BodyShape
## Where shots hit a person: a row of spheres that follows the stance. The server
## and the players use the same shape for survivors and enemies.

## [forward, up, radius, is head] for standing, crouching and lying.
const PARTS: Array[Array] = [
	[[0.0, 0.32, 0.20, false], [0.0, 0.72, 0.24, false], [0.0, 1.08, 0.27, false], [0.0, 1.36, 0.24, false], [0.05, 1.63, 0.15, true]],
	[[0.05, 0.28, 0.27, false], [-0.05, 0.64, 0.27, false], [0.02, 0.98, 0.25, false], [0.12, 1.26, 0.15, true]],
	[[-0.80, 0.12, 0.13, false], [-0.35, 0.14, 0.17, false], [0.05, 0.17, 0.21, false], [0.42, 0.26, 0.22, false], [0.74, 0.44, 0.15, true]],
]


## The first part on a ray: {"distance": INF when missed, "head": bool}.
static func hit(from: Vector3, direction: Vector3, at: Vector3, facing: Vector3, stance: int, thickness := 0.0) -> Dictionary:
	var best := {"distance": INF, "head": false}
	for part: Array in PARTS[stance]:
		var to: Vector3 = at + facing * float(part[0]) + Vector3.UP * float(part[1]) - from
		var along := to.dot(direction)
		var size := float(part[2]) + thickness
		var off := to.length_squared() - along * along
		if along > 0.0 and off < size * size:
			var distance := maxf(0.0, along - sqrt(size * size - off))
			if distance < float(best["distance"]):
				best = {"distance": distance, "head": part[3]}
	return best


## A point in the middle of the body, for aiming at it.
static func chest(at: Vector3, facing: Vector3, stance: int) -> Vector3:
	return at + facing * ([0.0, 0.0, 0.35][stance] as float) + Vector3.UP * ([1.15, 0.80, 0.25][stance] as float)
