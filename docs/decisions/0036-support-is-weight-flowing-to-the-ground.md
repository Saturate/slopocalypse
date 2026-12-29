# 0036. Support is weight flowing to the ground

Status: accepted
Date: 2026-12-29
Issue or PR: #161

## Context

City buildings take holes but nothing falls: a floor with no wall under it stays up. A block has about half a million voxels, too many to work out one by one after every blast. The server decides what falls, clients replay it, and tests run on three systems, so the same holes must give the same fall everywhere.

## Decision

`voxkit_core::support` works it out on coarse cells of 4 x 4 x 4 voxels, in integers only.

- **Nodes.** Inside a coarse cell, voxels that touch and carry the same limits are one node. A wall either side of a gap is two nodes, and so are a wall and the floor that meets it, if their limits differ.
- **Contacts.** Where two nodes touch, each voxel face carries so many kilograms per square metre. Down and hanging go by the weaker side. Sideways goes by the shear of what reaches out and the compression of what it rests in, so a concrete floor in a brick wall holds by the concrete, while a brick front hung on a floor's edge holds only by the brick.
- **Flow.** Every node's weight goes through the contacts to the ground (voxels at y = 0) as a maximum flow. What falls is every node that leftover weight can still reach through contacts with room. What is left then stands: nothing that stays leans on what fell, so one solve is enough.
- **The same answer every time.** That set is the same for every maximum flow. So a solve starts from the last one's flow, and still gives exactly what a building worked out from scratch gives. Tests compare the two after random cuts, and one pins a hash.
- **The warning.** The sum at 80 % of the strength runs first. If all weight arrives, so it does at 100 %, and that is the whole solve. If not, the full sum goes on from there, and what only fails at 80 % is `strained`: where to creak.

Limits the tests use, in kg per square metre. They belong in `data/materials.json` once the game reads them:

| Material | Down | Hanging | Sideways |
| --- | --- | --- | --- |
| concrete | 400,000 | 20,000 | 7,000 |
| brick, plaster, mortar | 160,000 | 500 | 1,000 |
| roof_tile (rafters counted in) | 160,000 | 5,000 | 9,000 |
| wood (joists) | 40,000 | 10,000 | 7,000 |
| painted_wood | 20,000 | 2,000 | 2,000 |
| sheet_metal | 60,000 | 20,000 | 10,000 |
| default | 60,000 | 4,000 | 4,000 |
| furniture | 4,000 | 1,000 | 1,500 |
| glass, bulb | 1,000 | 500 | 500 |

Sideways, divided by the density, is how far a material reaches out over nothing: 2.9 m for concrete, half a metre for brick. That gap is why a front wall comes down and the floors behind it stay.

## Alternatives

- **Is it still connected to the ground?** Cheap, but a building stands on its last pillar.
- **Passing weight down over and over until it settles.** Where it stops depends on the order and the number of rounds, so an update would not match a build from scratch.
- **Beams with bending, or springs.** Closer to real life, with floating point or many more rounds, and more to tune.
- **Relabelling blocked nodes between searches of the building.** Tried: weight that can't get out goes in circles, and the worst solves took longer.
- **Trimming thin leftovers after a fall.** Not needed: over 540 blasts no fall left a chain of coarse cells that wasn't there before.

## Consequences

- On an Apple M5 Pro with other work running, a five-floor block of 460,000 voxels takes about 3 ms to build and 3 to 6 ms with its first solve. One hole, update and solve, takes 1 to 3 ms, at worst 7. After dozens of holes along one front a hole takes up to 15 ms, so it belongs on a worker thread. Random noise filling the same grid takes half a second.
- There is no tipping: a tower on a thin foot at its edge stands while the foot isn't crushed. What falls can tip as a body.
- A cut that thins a wall inside one coarse cell, without going through, isn't noticed.
- Tears follow the coarse cells, so edges are straight in steps of 0.6 m until something roughens them.
- Things of equal limits share nodes. A front wall and a plaster ceiling do, which lets the wall hang on more than its edge. A floor material of its own avoids it.
- Buildings must be made so that they stand. Stair landings of brick and a loft filled with solid brick both fail untouched. A hollow loft under tiles, with the cross walls carried up, stands.
- Plaster ceilings a voxel thick hang by plaster's own limit, which holds for voxels up to 0.16 m at the 80 % share.
