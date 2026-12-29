# 0035. Vehicles are curved panels in named parts

Status: accepted
Date: 2026-12-29
Issue or PR: #681

## Context

The car was built from 8 cm voxels, so wheels, arches and the bonnet turned into steps, and paint, rubber and metal shared one dull surface. Buildings stay blocks (0034), but a car needs curves, and its parts should come off one by one later (#161).

A finer voxel grid, smoothed as it is meshed, was measured first. The old car took 14,300 triangles at 8 cm, 56,500 at 4 cm and 143,600 at 2.5 cm, and 2.5 cm is still wider than a panel gap. Smoothing moves the corners of those faces and removes none.

## Decision

- `PanelMesh` makes shapes directly: panels cut from a curved surface with holes and a rolled edge, turned shapes, bent tubes, swept profiles and bevelled boxes. Normals come from the shape, so few triangles look round.
- `CarParts` and `CarWheel` build the pickup from them, sized by the same parameters as before. Each part is closed on its inside and measured from its hinge or seat.
- `PartedModel` shows a model as one node per part. Meshes are made on a worker thread, once per set of values, and shared by every copy. They carry coarser versions for far off.
- One shader (`vehicle_surface.gdshader`) draws everything solid. A vertex holds its colour, its material in alpha (as in 0034), how near an edge it is, and its place on the whole vehicle. Wear, rust and mud are worked out from those, so there are no textures.
- A generator offers this through `looks()`. The asset library and `VoxPiece` show it in place of the voxels when there is one.

## Consequences

- A parked car in the city collides with boxes listed by `VoxCar.collision()`: the body with its windows, the open bed and every wheel. The car you drive collides with two boxes and its wheels' rays, as before.
- The mirrors reach past those boxes on purpose, so a car does not catch on a wall or a lamp post by its mirror.
- The voxels `VoxCar.build()` makes are only for the city block editor and the asset library's GPU voxels.
- The arches stand well clear of the tyres, because a wheel rises 20 cm on its springs while it is turned.
- A server never calls `looks()`, and builds no voxels for a parked car.
- One car is 23 surfaces to draw before shadows, against 5: its parts are separate, and glass is its own surface. Only cars with the same values share their draws.
- Dents and holes have no answer yet: a part can be hidden or swapped, but not carved as voxels can.
- One car costs about 42,300 triangles close by, twice the old one, 41,000 at 30 m and 23,500 at 60 m. At 1600 x 900 the GPU time it adds on an Apple GPU went from 0.1 to 0.4 ms, and ten cars from 0.3 to 1.1 ms (the old figures without wheels).
- Another vehicle needs its own parts class. The shapes, the shader and `PartedModel` are shared.
