# 0029. A body is a health model under the health component

Status: accepted
Date: 2026-12-29
Issue or PR: #567

## Context
One health number could not say where someone was hurt. Guns, blasts, falls, cars, the HUD,
saves, soldiers and missions all go through `HealthComponent`, and the game has to keep
working with body parts switched off.

## Decision
- `HealthComponent` keeps its number (0 to `max_health`) and its signals. A module may hang a
  `HealthModel` under it, which takes the damage and says what share of the health is left.
  The body module's `BodyModel` is one; cars, targets and a game without the module have none.
- Damage carries a part and a kind (round, blast, fall, other). The part comes from
  `BodyZones`, in the player module, so guns and armour ask the same question. Armour covers
  parts, and no longer covers the arms.
- A blast is dealt once per person, spread over the parts by how near each is and how large it
  is, so the edge of a blast does not kill through the small head.
- Falls hurt players only. Soldiers are dropped in from the air.
- What injuries do to someone is written to `player.limits` (`BodyLimits`). Movement, guns and
  loading read that and know nothing about bodies.
- The rules (`BodyRules`) are pure functions over a dictionary and `body.json`.
- Medical items name `body.treat` as their use. The first-aid kit also keeps `heal`, which the
  inventory uses itself when no module answers. The server times a treatment and spends the
  item only when it finishes.
- A severed limb is an ordinary item whose data says whose it is, which part, and when it
  spoils (wall-clock time, so it also ages while the server is down).
- Every player is told how every player is, packed into 29 bytes when it changes, so
  teammates can see who needs help and treat the right part.

## Alternatives
- Seven health components on a player: everything that asks "how much health" or listens for
  `died` would have had to change.
- Rules in Rust: they are still being tuned; AGENTS.md says to move a rule once it settles.

## Consequences
- The network protocol goes to 11 and saves to schema 9.
- A crawling player still has an upright capsule, lower than a crouched one, so legs trailing
  behind it can't be hit.
- A destroyed stomach reports a `drain` that nothing uses until food and water (#568).
- The one health number is never better than the worst part that can kill, so soldiers and the
  HUD still know when someone is close to death.
- A soldier who loses an arm surrenders: they carry only a rifle, and that takes two hands.
- Dying mends the body. A limb lost before it still fits its owner until it spoils, should they
  lose the same one again.
- With the body module off, only the first-aid kit works; the other medical items are still
  found and sold but do nothing.
