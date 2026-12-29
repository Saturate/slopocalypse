# 0031. Rounds fly, and people are hit where the shooter saw them

Status: accepted
Date: 2026-12-29
Issue or PR: #566

## Context
Shots were instant rays, traced on the server the tick the trigger was pulled. Range meant
nothing, a tracer was a line drawn after the fact, and a player on a slow connection had to
aim ahead of what they saw. One event, `weapon.fired`, said both that a gun went off and what
it hit, and about 20 listeners read it.

## Decision
- Every hitscan gun now sends a round into `RoundFlights` (one node under the weapons module).
  The server steps all of them each tick in Rust (`Ballistics`): gravity, drag as a share of
  speed lost per metre, one ray for each stretch so nothing is skipped at any speed. Only
  rounds that touched something come back to GDScript, which judges the hit.
- A round flies its first tick the moment it is fired, about 15 m. Close fights feel as before.
- Three events instead of one: `weapon.fired` (a round left a gun), `weapon.landed` (it hit
  something or was spent, once for each thing it went through) and, on the server only,
  `weapon.near_miss` (it passed within 3 m of someone, or stopped in a wall that close).
- The rays skip people. Rust keeps a short history of where everyone stood and tests a round
  against where its shooter saw them: their round trip plus `smooth_delay`, never more than
  `max_rewind_ms`. The rest of the hit code gets the round moved by the same distance, so the
  head and body zones are read from the pose they have now, and clients are told that place.
- Clients are told the start and velocity and fly the same round for the picture. What it hit
  is told by the server, never worked out by a client. `struck` says it hit something even
  when that thing is too far off for the client to have loaded.
- Going through a wall keeps the speed, and takes the wall's `resistance` off the penetration.
- A gun's `range` used to be where its shots stopped. Now a round does all its damage within
  it, then less, down to `far_damage_share` at twice the range. Short guns stay short.

## Alternatives
- A physics body for each round: engine cost for each one, and thin walls get skipped.
- Stepping in GDScript: one ray and a dozen operations for each round, for 500 rounds, is
  several times the budget of 1 ms a tick.
- Clients deciding hits: feels instant on any connection, and lets a changed client hit anyone.
- Rewinding whole poses: right for a crouch taken within the last quarter second, but it means
  storing bones for everyone. The position is what moves far.

## Consequences
Someone who just ran behind a wall can still be hit for up to `max_rewind_ms`, since the
shooter still saw them. A round takes as long to be told as it takes to fly, so a kill at
300 m comes about 0.4 s after the shot. A listener must pick the event it means: sound and
muzzle on `weapon.fired`, blood and holes on `weapon.landed`. Rockets keep their own flight.
Revisit if poses need rewinding too.
