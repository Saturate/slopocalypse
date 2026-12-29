# 0032. Grass is grown by the shader from a map of the ground

Status: accepted
Date: 2026-12-29
Issue or PR: #329

## Context

Grass was a list of tufts per chunk, half a tuft a square metre, each placed in GDScript and copied into a buffer. It read as dots on bare ground, and a thick field would have meant tens of thousands of placements per chunk.

## Decision

Every 16 m square round the camera draws the same planting of clumps. A small texture per square (`GrassMap`, a texel each half metre) says how high the ground is, how tall the grass stands, how dry it is and how thick it grows, and the vertex shader stands, sizes, colours and thins the clumps from it. Maps are made on worker threads, and the squares' textures are the layers of one array, so putting a square in is one small upload.

- What grows where is decided in `GrassMap` alone: tall and short patches, short verges, sites and camp, nothing on roads, water, yards, clearings or craters.
- `VoxelWorld.ground_changed` says when ground changed; the squares over it get a new map.
- The server draws no grass, and nothing is sent. It only asks how much stands at a point, for hiding in it.

## Consequences

- Thicker or taller grass costs the graphics card, not script time.
- What presses the grass down is a second texture, 64 m wide, that wraps round as the camera moves (`GrassPress`). A texel keeps which way and how hard it was pressed, when, and for how long, so the shader raises the grass again by itself and script only works for what moves. Blasts reach too many texels for that, so the last four go to the shader as a list.
- Each client works that out from what it sees; nothing is sent, and marks out of reach are forgotten.
- The server works out the same grass at a point (`GrassMap.cover_at`) without drawing any, so soldiers and players agree on where someone can hide. Grass pressed flat is the exception: only clients know of it, so it hides as if it stood. The rule for hiding is the enemies module's; the world only says how much grass there is.
- Scorched grass is worked out from the craters themselves, so it lasts as long as they do and a late joiner sees the same.
