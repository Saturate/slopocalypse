# 0024. Lighting looks are overrides, and `clean` is the default

Status: accepted
Date: 2026-12-28
Issue or PR: #624, #532

## Context
The noon sky clipped to white, golden hour tinted light, shadow and sky the same orange,
rooms turned blue, and the city at night read as day. Comparing fixes needed several
lightings of the same scene, picked per run, from data.

## Decision
- A look (`modules/daytime/data/looks.json`) is a set of overrides on the world's
  environment, sun and sky and on the hours in `daytime.json`. Looks extend each other.
  `DayLighting` puts the world's own values back before it applies another.
- The game uses `clean`: AgX tone mapping, a blue sky with less sunlit haze, ambient light
  that is mostly a neutral colour instead of all sky, cool shadows at sunset, and a dimmer
  moon with enough fill to see by. `--look=current` shows the lighting from before.
- Looks are client-only. The server never loads them.

## Alternatives
- SDFGI: rooms went almost black, and it cost more GPU time than `clean`.
- An 8192 shadow map with softer filtering, and 2x MSAA: about 4 ms more GPU time in the city
  together, for little change in the pictures. They stay in the `shadows`, `moody` and
  `painterly` looks (MSAA as the `msaa` setting) for a future quality setting.
- A sun with an angular size: light leaked onto walls that stand in shade at dusk.
- `moody` and `painterly`: a blind review ranked them second and third of four.

## Consequences
- Changing the world's light means checking the look too: `daytime.json` and the world
  builder no longer hold the final values.
- Ambient light is still the same everywhere, so a cellar is as bright as a room with
  windows. Revisit with sky visibility baked into the voxel meshes (#624, "Later").
