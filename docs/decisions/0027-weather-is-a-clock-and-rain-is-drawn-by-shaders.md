# 0027. Weather is a clock, and rain is drawn by shaders

Status: accepted
Date: 2026-12-28
Issue or PR: #631

## Context
Everyone on a server has to see the same weather, it has to change without jumps, and it
touches things several modules own: light, sound, ground, the sky.

## Decision
- `WeatherClock` holds the weather: its kind, and how far cloud, rain and wet ground have come.
  It is pure. The server and every client run the same one, as they do with `DayClock`. Only
  the server picks what comes next, from weights in `weather.json`. It sends the state when it
  turns, when someone joins, and every ten seconds.
- The `weather` module draws rain and wet ground. Other modules follow `weather.changed`, sent
  on each machine alone: `daytime` greys and dims the light (`overcast` in `daytime.json`, on
  top of whichever lighting look is on), `audio` plays the rain and muffles it under a roof.
- Drops and splashes are one mesh each. Their shaders work out where every drop is from its own
  random numbers and the time, wrapped round the camera, and hide it below the roof map of
  decision 0026.

- Lightning is picked by the server alone and sent as a place, a seed and whether it is a bolt,
  so everyone sees the same strike. A flash is the sun or moon standing in for it for half a
  second: its shadows are right, and no light is added that every frame would pay for. Flashes
  rise once and fade, and are at least three seconds apart: the server keeps to it whatever the
  data says, and each client refuses a sooner one whatever its server sends.

## Alternatives
- A light of its own for lightning: a second directional light with shadows halves the shadow
  map's share for the sun and has to be paid for while it is on.
- `GPUParticles3D` with a height field collider: it would need its own picture of the roofs,
  drawn again as the player moves, beside the map wet ground already uses.
- Weather worked out from the time and a seed, with nothing sent: an admin could not change it,
  and rain could not depend on anything that happens.

## Consequences
- Rain costs about 0.2 ms of GPU time or less in a city street, and nothing on the processor
  beyond the roof map.
- Rain further than 13 m away is only the thicker fog.
- Drops fall straight past overhangs they should drift under, as roofs are only known from above.
- Rain changes nothing in the rules yet: soldiers see and hear as before.
