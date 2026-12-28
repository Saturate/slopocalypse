# 0028. Armour answers the gun, and its wear lives on the item

Status: accepted
Date: 2026-12-28
Issue or PR: #565

## Context
Rounds have had a penetration and an armour damage since #564, with nothing to use them on.
Vests and helmets need to sit between the gun and the body, wear down, be looted off the dead
in the state they were in, and be possible to leave out of the game.

## Decision
- Before a round hurts someone the server's gun publishes `weapon.hit_body` with the target,
  the point, whether it is the head, the round and its damage. Whoever protects the body
  lowers `damage` and says what happened in `armour` (0 nothing in the way, 1 stopped, 2
  through). With the armour module gone nobody answers and guns work as before.
- What happened travels in the shot's replay (`_replay_shot`), so hit markers, sound and blood
  agree on every screen without judging it again.
- Durability is item data by uid (0023): `durability` and `most`. A piece without them is new.
  Dropping, looting and saving needed nothing new.
- Only the class, the penetration and what is left decide the odds; there is no hidden
  second roll. The rules are pure functions (`ArmourRules`) over `armour.json`.
- Soldiers are dressed by the armour module when they spawn, not by the enemies module.
- The trader asks `trader.appraise` what a worn item is worth and what mending it takes, and
  does the paying. A repair always costs more than it adds to the sale price (a test holds it).
- There is no item weight in the game, so what a piece weighs is its `slowdown`.

## Alternatives
- Lowering damage in `HealthComponent`: it knows neither the round nor where it hit, and
  falls, blasts and cars would go through the same code.
- Rules in Rust, like the ammo rules: they are a few lines and still being tuned; AGENTS.md
  says to start in GDScript and move a rule once it settles.

## Consequences
- Blasts, cars and falls ignore armour. They have no zone; #567 is the place to decide it.
- The zone comes from the height of the hit on the capsule, so an arm in front of the chest
  counts as the chest until body parts exist (#567).
- The basic body wears a cap and a bare rig, so armour is only ever seen on those who have it.
