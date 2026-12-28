# 0026. Wet ground is one shader fed by globals

Status: accepted
Date: 2026-12-28
Issue or PR: #631

## Context
Rain needs ground that gets wet, in the city, on country roads and on the terrain, which
three modules draw. Ground under a roof has to stay dry. The city already takes about 20 ms
of GPU time a frame on the development Mac, so wet ground has to be cheap.

## Decision
- `core/shaders/wet_ground.gdshaderinc` wets a surface. Roads and pavements use it through
  `WetGround.material()`, the terrain through its own shader. Buildings, trees and people keep
  their ordinary material and stay dry.
- How wet the world is, and what has a roof over it, are global shader uniforms declared in
  `project.godot`. The `weather` module sets them. With the module gone they stay dry.
- The server owns the wetness and sends it to clients.
- `RoofWatch` casts up to 224 rays a tick (2.25 µs each in the city) straight down round the
  camera into `SkyCover`, a wrapping 64 m map of the highest solid thing over each half metre.
  That many keep up with a car flat out. Standing still takes a quarter. Rain can ask the
  same map.
- Reflections are Godot's screen-space ones, on only while the ground is wet, with a player
  setting to turn them off.

## Alternatives
- Wetting every voxel surface: measured at about 1.9 ms more GPU time in a city street at
  night, against 0.3 ms or less for the ground alone, for walls and roofs that hardly show it.
- Finding roofs by drawing the city from above: 8.4 ms of GPU time for each redraw.
- Roofs from each building's plan: every kind of building would have to publish one, and a
  broken roof would go on keeping the rain out.

## Consequences
- New ground that should get wet uses `WetGround.lay(mesh)` or includes the shader.
- Screen-space reflections only show what is on screen. The rest mirrors the sky.
- After a jump (joining, respawning) the map fills from the middle outward in about a second,
  and until then sheltered ground looks wet. A broken roof is noticed within about five.
- Sheltered ground more than 32 m away looks wet until you come nearer.
- Tree crowns have no solid collision, so they keep nothing dry.
