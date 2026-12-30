# 0039. Factions live in bases on the map

Status: accepted
Date: 2026-12-29
Issue or PR: #343

## Context

Soldiers appeared in squads at random spots round the map. A faction was a colour and a list of who it shoots at: it came from nowhere, and beating a squad changed nothing about who comes next. Factions should have a home they set out from, to loot the city or to take a house there.

## Decision

- A base is a kind of map site (`sites.kinds.base` in the map recipe), three to a map, so it gets its level pad, its track to the road and its distance from other sites like any farm. Its buildings are pieces in `sites.json`.
- The `bases` module gives each base a faction. It works that out from where the bases lie, so every machine agrees and nothing is sent or saved.
- Each base has soldiers of its own at fixed posts and on fixed routes (`bases.json`). They are ordinary guards from the `enemies` module, and count toward its limit of soldiers.
- The dead are replaced one at a time, and only while no player is near. Someone who clears a base has it to themselves until they leave.

## Alternatives

- Bases inside the city: closer to what they fight over, but the city plan has no room for a yard, and `CityHold` already gives a faction a house there.
- A list of base places in the save. The map comes from its seed, so the places do too.

## Consequences

- Adding a kind of site changes which spots the later kinds get, so bases are placed last and every site that was there before stays where it was.
- Squads still appear at random spots. The next step has them set out from their base and walk to the city by road.
- A base that was cleared fills again. If clearing one should matter for longer, the count of its dead has to go into the save.
