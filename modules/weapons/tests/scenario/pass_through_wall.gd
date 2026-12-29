extends StaticBody3D
## A stand-in wall for the pass-through tests, mirroring a material's rules: a round goes on
## through (0.5 m on, at `scale` of its damage) when its `penetration` beats the wall's
## `resistance`, and stops otherwise. Counts the rounds that asked.

var resistance := 10.0
var scale_left := 0.6
var asked := 0


func bullet_exit(point: Vector3, direction: Vector3, _damage: float, penetration: float) -> Dictionary:
	asked += 1
	if penetration <= resistance:
		return {}
	return {"exit": point + direction.normalized() * 0.5, "scale": scale_left, "resistance": resistance}
