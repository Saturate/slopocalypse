class_name PhysicsLayers
extends RefCounted
## Collision layers that more than one module relies on, as bit values.

## Things you can see through or not: everything solid, on the default layer.
const SOLID := 1
## Blocks eyes but not bodies or bullets: tree crowns and foliage. Guards' sight rays look
## for it; walking, driving and shooting go straight through.
const SIGHT := 2
## Loose chunks of broken buildings, on each client alone: they land on the ground and
## buildings, and nothing else notices them (bodies walk through, bullets and eyes ignore them).
const DEBRIS := 4
## Window panes: they stop bodies and bullets but not eyes, so sight rays (`SOLID | SIGHT`)
## pass them. Anything that moves collides with `SOLID | GLASS`.
const GLASS := 8
## People (players, soldiers, civilians), on top of SOLID: a shot asks the physics engine
## for the bodies near its path on this layer alone, to check whether it went through a
## head (HeadHitbox). Nothing collides with it on its own.
const BODIES := 16
## Every layer a bullet should stop at.
const BULLETS := 0xFFFFFFFF & ~SIGHT & ~DEBRIS
