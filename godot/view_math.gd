# Drawing helpers. No game rules here.
extends RefCounted

# Objects nearer than this are drawn at their real distance.
# Low enough that a sun and planets at their real distances stay within the
# cameras' reach.
const NEAR_LIMIT := 100000.0


# Where to draw something that is really `distance` metres away. Far objects
# are pulled closer (and must be shrunk by the same ratio) so that they stay in
# camera range. Farther centres stay farther. Two planets close to each other
# and far from the ship could still be drawn overlapping.
static func drawn_distance(distance: float) -> float:
	if distance <= NEAR_LIMIT:
		return distance
	return NEAR_LIMIT * (1.0 + log(distance / NEAR_LIMIT))
