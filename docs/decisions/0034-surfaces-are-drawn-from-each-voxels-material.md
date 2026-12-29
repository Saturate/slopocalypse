# 0034. Surfaces are drawn from each voxel's material

Status: accepted
Date: 2026-12-29
Issue or PR: #259

## Context

Buildings read as plain coloured blocks up close. Smaller voxels would add detail, but half the size is eight times as many cells to store, mesh and send. Smoothing everything would cost the look and most of the generators.

## Decision

Voxels stay the shape and the thing that breaks. The mesher writes each voxel's material into the vertex colour's alpha (1 - index / 255), and `voxel_surface.gdshader` works out the pattern (bricks in mortar, concrete, plaster, tiles, boards) from the place on the wall.

- Generators say what each part is made of; an unmarked part draws plain.
- Glass blends by alpha, so its faces carry no material.
- Patterns fade to plain colour before they are small enough to shimmer. The far stand-ins (0033) draw plain.
- `wall.gd` keeps real bricks, since those come out one by one.

## Consequences

- No extra textures or meshes. Faces of different materials no longer merge, which adds a few quads where they meet.
- Alpha on layered voxel meshes is taken: nothing else may use it.
- With a wall filling the view at 3200 x 1800 the GPU cost rose from 2.6 to 3.4 ms on an Apple GPU.
- The drawn bricks don't follow what breaks: a hole cuts whole voxels through them.
