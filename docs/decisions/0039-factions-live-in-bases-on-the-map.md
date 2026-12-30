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
- Those who died or gave up are replaced one at a time, at their post, and only while every player is too far off to be sent it. Someone who clears a base has it to themselves until they leave. They do not walk there from the barracks: soldiers walk in straight lines, and everyone far from players is asleep.

- Each base sends squads to the city: by its track and the road, along the pavements to a house's door, some time there, and home the same way. A squad nobody is near is a record moving along that way at walking pace. Its soldiers are put into the world when a player comes within 350 m, further off than clients are sent anyone, and taken out again past 400 m, or half a minute later when they are in a fight. Losses stay with the squad. Nobody sets out from a base while a player is within that distance of it. Someone who joins or comes back to life right beside a squad does see it appear.

## Alternatives

- Soldiers walking the whole way for real: they sleep when no player is near (#514), so they would never arrive, and keeping them awake costs a server tick for people nobody sees.

- Bases inside the city: closer to what they fight over, but the city plan has no room for a yard, and `CityHold` already gives a faction a house there.
- A list of base places in the save. The map comes from its seed, so the places do too.

## Consequences

- Bases are placed after every other kind of site, so those keep their spots. Tracks and power lines are routed afterwards and go round the new yards, so some run differently.
- A base whose track would be too long is dropped. The test checks that both shipped recipes get all three; another seed may not.
- The recipes changed, so a world saved before is set aside and a new one starts (0012).
- The map's wandering squads still appear at random spots, beside the ones from the bases.
- A squad on its way is not saved. After a restart each base has squads somewhere along the way again.
- A house in the city (`CityHold`) is taken by a squad that got there, once none has been held for a while and no player is near to see it: soldiers can't walk up stairs to a post, so they are put at their posts. That squad stays, and its base sends another. The first house is held from the start, so there is one to find. With the bases module off, houses are taken by squads that are simply there, as before.
- What a squad carries home is rolled when its soldiers appear on the way back, not taken from the city's crates.
- A base that was cleared fills again. If clearing one should matter for longer, the count of its dead has to go into the save.
